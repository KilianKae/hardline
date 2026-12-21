class_name MarbleServer
extends RefCounted
## The Dropline host's authority (lives on the host's marble scene; hears
## players only through Net messages, its own and its couch guests' through
## the loopback, like Skidline's RaceServer).
##
## Unlike Skidline, where each peer drives its own car, the host simulates
## every marble here, because marbles knock each other about and only one
## machine can decide a collision. Players send their pushes (MB_INPUT, 60
## Hz, each packet repeating the last few for loss); the host applies one
## input per player per tick in sequence order and acknowledges the last
## one it used in every snapshot, so a client can rewind its predicted
## marble to the host's state and replay the inputs still in flight. Bots
## think here, on the host's own states.
##
## Phases: WARMUP (roll about on the start pad while people join) ->
## COUNTDOWN (held on the grid) -> RACING -> RESULTS -> the next course's
## COUNTDOWN ... after the last course, the match standings and a new match.

enum Phase { WARMUP, COUNTDOWN, RACING, RESULTS }

const P := preload("res://scripts/marble/marble_physics.gd")
const POINTS := RaceServer.POINTS
const WARMUP_TIME := 12.0
## Alone with bots: a short look at the pad, then the countdown (which
## names the course). Time to first shove from QUICK RACE: about 7 s.
const WARMUP_SOLO := 1.5
const JOIN_EXTEND := 8.0
const COUNTDOWN_TIME := 3.5
## After the winner: the rest get this long to come home.
const FINISH_GRACE := 14.0
## Bots get this long once every human is home; any still rolling then
## are given the time their pace so far projects (shown as "~0:31.4", full
## points), not a DNF (audit 3: the results read as if every bot crashed).
const BOT_GRACE := 5.0
## The slowest pace a projection assumes (m/s).
const PROJECT_MIN_SPEED := 4.0
## A course ends at the latest after its par times this.
const TIME_LIMIT := 2.5
const RESULTS_TIME := 8.0
const FINAL_TIME := 13.0
## Snapshots every this many ticks (30 Hz), flow every second.
const SNAP_TICKS := 2
const FLOW_INTERVAL := 1.0
## Queued inputs beyond this many: skip ahead (the client ran ahead of us).
const INPUT_BACKLOG := 6
const INPUT_KEEP := 3
## Knocks at least this hard are announced (sound and sparks everywhere).
## Softer ones are the constant jostle of a pack: no fuss.
const BUMP_LOUD := 2.5
const BOT_NAMES := ["Pebble", "Taw", "Glint", "Onyx", "Cobalt", "Quartz", "Mica", "Jasper", "Flint", "Opal", "Shale", "Agate"]

class Rec:
	var id := 0
	var name := ""
	var bot := false
	var guest := false
	var color := -1
	var color_pref := -1
	var pattern := 0
	var in_race := false
	var st := MarblePhysics.MarbleState.new()
	var brain: MarbleBot
	## Inputs waiting: seq -> [Vector2 push, buttons].
	var inputs := {}
	var ack := -1
	var last_push := Vector2.ZERO
	var starved := 0
	var finished := false
	var finish_time := 0.0
	var finish_order := 0
	## A bot's time and place projected at the end (it was still rolling).
	var projected := false
	var place := 0
	var points := 0
	var gained := 0
	var falls := 0

var scene: Node
var course: MarbleCourse
var course_id := ""
var match_ids: Array = []
var round := 1
var rounds := 4
var players := {}
var phase := Phase.WARMUP
var left := WARMUP_TIME
var race_time := 0.0
## Course clock in ticks (sweepers turn by it; snapshots carry it).
var tick := 0
var setup := {}
var _snap_in := 0
var _flow_in := 0.0
var _finishers := 0
var _first_finish := -1.0
var _humans_home := -1.0
var _bump_cool := {}
var _rng := RandomNumberGenerator.new()
var stats := {"courses": 0, "matches": 0, "finishes": 0, "falls": 0, "knocks": 0, "inputs": 0, "starved": 0, "skipped": 0}

func _init(s: Node) -> void:
	scene = s
	_rng.randomize()
	MarbleConfig.ensure()
	rounds = MarbleConfig.courses
	match_ids = CourseDefs.match_courses(rounds, MarbleConfig.fresh, MarbleConfig.seed)
	var first := MarbleConfig.first_course
	if CourseDefs.has(first) and match_ids.has(first):
		# Start the match from that course (tests, or a host's pick).
		var at := match_ids.find(first)
		match_ids = match_ids.slice(at) + match_ids.slice(0, at)
	elif CourseDefs.has(first):
		match_ids[0] = first
	course_id = match_ids[0]
	course = CourseDefs.build(course_id)
	setup = _make_setup([])
	left = MarbleConfig.warmup if MarbleConfig.warmup > 0.0 else WARMUP_TIME

static func now() -> float:
	return Net.now()

func _make_setup(grid: Array) -> Dictionary:
	# "gen" and "geo" (the generator's version, the course geometry's hash)
	# let a client check it rebuilt the same course from the id.
	return {"course": course_id, "round": round, "rounds": rounds, "grid": PackedInt64Array(grid), "courses": PackedStringArray(match_ids),
		"gen": CourseGen.VERSION, "geo": course.geometry_hash()}

# --- Roster ---------------------------------------------------------------------------

func handle(from: int, msg: Array) -> void:
	match int(msg[0]):
		Proto.HELLO: _on_hello(from, str(msg[2]))
		Proto.MB_INPUT: _on_input(from, int(msg[1]), msg[2])
		Proto.MB_LOOK: _on_look(from, int(msg[1]), int(msg[2]))

## The host's own player and its couch guests (returns the guests' ids).
func add_local(id: int, pname: String, guest_names := PackedStringArray()) -> Array:
	_join(id, pname, false)
	var ids: Array = []
	for i in range(guest_names.size()):
		if players.size() >= Net.MAX_PLAYERS:
			break
		var gid := Net.free_bot_id()
		Net.add_bot(gid)
		var rec := _join(gid, guest_names[i], false, true)
		rec.pattern = (MarbleConfig.pattern + i + 1) % MarbleConfig.PATTERNS.size()
		ids.append(gid)
	fill_bots()
	return ids

func _on_hello(from: int, pname: String) -> void:
	if Net.is_bot(from):
		_remove_bot(from)
	if players.has(from):
		return
	if players.size() >= Net.MAX_PLAYERS:
		_remove_bot(_last_bot())
	if players.size() >= Net.MAX_PLAYERS:
		Net.refuse(from, "The race is full")
		return
	Net.accept(from)
	_join(from, Settings.clean_name(pname), false)
	fill_bots()
	if phase == Phase.WARMUP:
		left = maxf(left, JOIN_EXTEND)
		_send_flow()

func _join(id: int, pname: String, bot: bool, guest := false) -> Rec:
	var rec := Rec.new()
	rec.id = id
	rec.name = pname
	rec.bot = bot
	rec.guest = guest
	if id == Net.local_id:
		rec.color_pref = Settings.color_pref
		rec.pattern = MarbleConfig.pattern
	elif bot:
		rec.pattern = _rng.randi() % MarbleConfig.PATTERNS.size()
		rec.brain = MarbleBot.new(MarbleConfig.bot_level(), _rng.randi())
	_assign_color(rec)
	# Warm-up: everyone rolls at once. Mid-race arrivals watch until the next course.
	rec.in_race = phase == Phase.WARMUP
	P.place(rec.st, course, course.grid(_free_slot()), players.size() % 8)
	rec.st.ghost = 1.0
	players[id] = rec
	if not bot and not guest:
		Net.send_to(id, [Proto.WELCOME, id, Proto.PROTOCOL, _full_state(id)])
	Net.broadcast([Proto.JOINED, id, rec.name, rec.color, bot], true, id)
	Net.broadcast([Proto.MB_LOOK_SET, id, rec.color, rec.pattern], true, id)
	print("[marble-host] %s%s joined (%d players)" % [pname, " (bot)" if bot else "", players.size()])
	return rec

func _free_slot() -> int:
	return players.size() % 8

func _full_state(id: int) -> Dictionary:
	var roster: Array = []
	for r: Rec in players.values():
		roster.append([r.id, r.name, r.color, r.pattern, r.bot, r.in_race, r.points])
	return {
		"game": "marble", "setup": setup, "phase": phase, "left": left, "race_time": race_time,
		"tick": tick, "roster": roster, "you": id,
	}

func remove_player(id: int) -> void:
	if players.erase(id):
		Net.broadcast([Proto.LEFT, id])
		fill_bots()
		_check_end()

## Seats for bots: every empty one (FILL), or exactly the host's number.
func fill_bots() -> void:
	var humans := 0
	var bots := 0
	for r: Rec in players.values():
		if r.bot:
			bots += 1
		else:
			humans += 1
	var want := Net.MAX_PLAYERS - humans if MarbleConfig.bots == MarbleConfig.FILL else MarbleConfig.bots
	want = clampi(want, 0, maxi(0, Net.MAX_PLAYERS - humans))
	while bots > want and _remove_bot(_last_bot()):
		bots -= 1
	while bots < want:
		var id := Net.free_bot_id()
		Net.add_bot(id)
		_join(id, _bot_name(), true)
		bots += 1

func _remove_bot(id: int) -> bool:
	var rec: Rec = players.get(id)
	if rec == null or not rec.bot:
		return false
	players.erase(id)
	Net.remove_bot(id)
	Net.broadcast([Proto.LEFT, id])
	return true

func _last_bot() -> int:
	var found := -1
	for r: Rec in players.values():
		if r.bot:
			found = r.id
	return found

func _bot_name() -> String:
	var used := {}
	for r: Rec in players.values():
		used[r.name.to_lower()] = true
	var names: Array = BOT_NAMES.duplicate()
	names.shuffle()
	for n: String in names:
		if not used.has(n.to_lower()):
			return n
	return "Marble%d" % (players.size() + 1)

func _assign_color(rec: Rec) -> void:
	var used := {}
	for r: Rec in players.values():
		if r != rec and r.color >= 0:
			used[r.color] = r
	var n := Player.COLORS.size()
	var want := rec.color_pref
	if want >= 0 and want < n:
		var holder: Rec = used.get(want)
		if holder == null:
			rec.color = want
			return
		if holder.bot and not rec.bot:
			rec.color = want
			holder.color = -1
			_assign_color(holder)
			Net.broadcast([Proto.MB_LOOK_SET, holder.id, holder.color, holder.pattern])
			return
	if rec.color >= 0 and not used.has(rec.color):
		return
	for i in range(n):
		if not used.has(i):
			rec.color = i
			return
	rec.color = players.size() % n

func _on_look(from: int, color: int, pattern: int) -> void:
	var rec: Rec = players.get(from)
	if rec == null:
		return
	rec.color_pref = clampi(color, -1, Player.COLORS.size() - 1)
	rec.pattern = clampi(pattern, 0, MarbleConfig.PATTERNS.size() - 1)
	if rec.color_pref >= 0 and rec.color != rec.color_pref:
		rec.color = -1
	_assign_color(rec)
	Net.broadcast([Proto.MB_LOOK_SET, from, rec.color, rec.pattern])

# --- Inputs ---------------------------------------------------------------------------

## MB_INPUT: triples (x, z, buttons), oldest first, the last one is `seq`.
func _on_input(from: int, seq: int, data: PackedFloat32Array) -> void:
	var rec: Rec = players.get(from)
	if rec == null or rec.bot or data.size() % 3 != 0 or data.size() > 3 * 8:
		return
	var n := data.size() / 3
	for k in range(n):
		var s := seq - (n - 1 - k)
		if s <= rec.ack or rec.inputs.has(s):
			continue
		var push := Vector2(data[k * 3], data[k * 3 + 1])
		if not push.is_finite():
			continue
		rec.inputs[s] = [push.limit_length(1.0), int(data[k * 3 + 2]) & (P.BTN_RESET | P.BTN_HOP)]
	# A client far ahead (or a forged seq): keep only the freshest few.
	if rec.inputs.size() > 64:
		_trim(rec, INPUT_KEEP)

## The next input in order: the one after the last used; a missing one is
## skipped; none queued repeats the last push (and leaves `ack` alone).
func _next_input(rec: Rec) -> Array:
	if rec.inputs.is_empty():
		rec.starved += 1
		stats.starved += 1
		return [rec.last_push, 0]
	if rec.ack < 0 or rec.inputs.size() > INPUT_BACKLOG:
		_trim(rec, INPUT_KEEP if rec.ack >= 0 else 1)
	var want := rec.ack + 1
	if not rec.inputs.has(want):
		var lowest := -1
		for s: int in rec.inputs:
			if lowest < 0 or s < lowest:
				lowest = s
		want = lowest
	var inp: Array = rec.inputs[want]
	rec.inputs.erase(want)
	rec.ack = want
	rec.last_push = inp[0]
	stats.inputs += 1
	return inp

func _trim(rec: Rec, keep: int) -> void:
	var keys: Array = rec.inputs.keys()
	keys.sort()
	var drop := keys.size() - keep
	for i in range(maxi(0, drop)):
		rec.inputs.erase(keys[i])
		stats.skipped += 1
	if not keys.is_empty() and drop > 0:
		rec.ack = maxi(rec.ack, int(keys[drop - 1]))

# --- Simulation -------------------------------------------------------------------------

func racers() -> Array:
	var out: Array = []
	for r: Rec in players.values():
		if r.in_race:
			out.append(r)
	return out

## Tests (--marble-shove): the bot farthest from every player goes over
## the side, so a screenshot can catch the fall cam.
func _test_shove() -> void:
	var far: Rec = null
	var best := -1.0
	for r: Rec in racers():
		if not r.bot or r.st.finished or not r.st.grounded:
			continue
		var gap := INF
		for h: Rec in racers():
			if not h.bot:
				gap = minf(gap, h.st.pos.distance_to(r.st.pos))
		if gap > best:
			best = gap
			far = r
	if far == null:
		return
	var d := course.dirs[clampi(far.st.idx, 0, course.dirs.size() - 1)]
	far.st.vel += Vector3(-d.z, 0.0, d.x).normalized() * 14.0 + Vector3.UP * 2.0
	print("[marble-host] test shove: %s, %.1f m from the nearest player" % [far.name, best])

## One host tick (60 Hz): inputs, physics, knocks, events, phases, snapshots.
func tick_once(dt: float) -> void:
	tick += 1
	var t := tick * P.DT
	var list := racers()
	var states: Array = []
	var humans: Array = []
	for r: Rec in list:
		states.append(r.st)
		if not r.bot and phase == Phase.RACING:
			humans.append(course.dist[clampi(r.st.idx, 0, course.dist.size() - 1)])
	for r: Rec in list:
		if r.bot and r.brain != null:
			r.brain.pace = MarbleBot.pace_for(r.brain.skill, course.dist[clampi(r.st.idx, 0, course.dist.size() - 1)], humans)
		var push := Vector2.ZERO
		var buttons := 0
		if r.bot:
			push = r.brain.think(r.st, course, states, dt, t)
			if r.st.grounded and r.st.vel.length() < 0.3 and phase == Phase.RACING and not r.st.finished:
				r.starved += 1
				if r.starved > 240:
					buttons = P.BTN_RESET
					r.starved = 0
			else:
				r.starved = 0
		else:
			var inp := _next_input(r)
			push = inp[0]
			buttons = int(inp[1])
		r.st.frozen = phase == Phase.COUNTDOWN
		if phase != Phase.RACING:
			buttons = 0
		P.step(r.st, push, dt, course, t, buttons)
		_events(r)
	var hits := P.knock_all(states)
	stats.knocks += hits.size()
	for key: Variant in _bump_cool.keys():
		_bump_cool[key] = float(_bump_cool[key]) - dt
		if _bump_cool[key] <= 0.0:
			_bump_cool.erase(key)
	for h: Array in hits:
		if float(h[2]) >= BUMP_LOUD:
			var a: Rec = list[h[0]]
			var b: Rec = list[h[1]]
			var key := Vector2i(mini(a.id, b.id), maxi(a.id, b.id))
			if not _bump_cool.has(key):
				_bump_cool[key] = 0.25
				Net.broadcast([Proto.MB_BUMP, a.id, b.id, float(h[2])])
	_phases(dt)
	_rank()
	_snap_in -= 1
	if _snap_in <= 0:
		_snap_in = SNAP_TICKS
		_send_snapshot()
	_flow_in -= dt
	if _flow_in <= 0.0:
		_send_flow()

func _events(r: Rec) -> void:
	var ev := r.st.events
	if ev & P.EV_FALL:
		r.falls += 1
		stats.falls += 1
		Net.broadcast([Proto.MB_FALL, r.id, r.st.cp])
	if phase != Phase.RACING:
		# Warm-up laps count for nothing.
		if ev & (P.EV_CHECKPOINT | P.EV_FINISH):
			r.st.cp = 0
			r.st.finished = false
		return
	if ev & P.EV_CHECKPOINT:
		Net.broadcast([Proto.MB_CHECK, r.id, r.st.cp, race_time])
	if ev & P.EV_FINISH and not r.finished:
		r.finished = true
		_finishers += 1
		r.finish_order = _finishers
		r.finish_time = race_time
		stats.finishes += 1
		if _first_finish < 0.0:
			_first_finish = race_time
		Net.broadcast([Proto.MB_FINISH, r.id, _finishers, race_time])
		print("[marble-host] %s finished %d at %.2f" % [r.name, _finishers, race_time])

func _rank() -> void:
	var list := racers()
	list.sort_custom(func(a: Rec, b: Rec) -> bool:
		var fa := a.finished or a.projected
		var fb := b.finished or b.projected
		if fa != fb:
			return fa
		if fa:
			return a.finish_order < b.finish_order
		if a.st.cp != b.st.cp:
			return a.st.cp > b.st.cp
		var da := course.dist[a.st.idx]
		var db := course.dist[b.st.idx]
		if da != db:
			return da > db
		return a.id < b.id)
	for i in range(list.size()):
		(list[i] as Rec).place = i + 1

## A snapshot row: [id, pos, vel, cp, idx, flags, fall, ghost, ack, place].
static func row(r: Rec) -> Array:
	var s := r.st
	return [r.id, s.pos, s.vel, s.cp, s.idx, s.flags(), s.fall, s.ghost, r.ack, r.place]

## A row back into a state (clients: the host's verdict on a marble).
static func apply_row(st: MarblePhysics.MarbleState, rw: Array) -> void:
	st.pos = rw[1]
	st.vel = rw[2]
	st.cp = int(rw[3])
	st.idx = int(rw[4])
	st.set_flags(int(rw[5]))
	st.fall = float(rw[6])
	st.ghost = float(rw[7])

func _send_snapshot() -> void:
	var rows: Array = []
	for r: Rec in racers():
		rows.append(row(r))
	Net.broadcast([Proto.MB_SNAP, tick, race_time, rows], false)

func _send_flow() -> void:
	_flow_in = FLOW_INTERVAL
	Net.broadcast([Proto.MB_FLOW, phase, maxf(left, 0.0)])

# --- Phases -----------------------------------------------------------------------------

func _phases(dt: float) -> void:
	match phase:
		Phase.WARMUP:
			var humans := 0
			for r: Rec in players.values():
				if not r.bot and not r.guest:
					humans += 1
			if humans <= 1 and MarbleConfig.warmup <= 0.0:
				left = minf(left, WARMUP_SOLO + 0.5)
			left -= dt
			if left <= 0.0:
				_start_countdown()
		Phase.COUNTDOWN:
			left -= dt
			if left <= 0.0:
				_go()
		Phase.RACING:
			race_time += dt
			if MarbleConfig.shove_at > 0.0 and race_time >= MarbleConfig.shove_at and race_time - dt < MarbleConfig.shove_at:
				_test_shove()
			if _first_finish >= 0.0:
				left = _first_finish + FINISH_GRACE - race_time
			else:
				left = course.par * TIME_LIMIT - race_time
			if left <= 0.0:
				_end_course()
			else:
				_check_end()
		Phase.RESULTS:
			left -= dt
			if left <= 0.0:
				_next_course()

## Host: start now (Enter during the warm-up).
func skip_warmup() -> void:
	if phase == Phase.WARMUP:
		left = 0.0

func _start_countdown() -> void:
	# Grid: the match leader starts at the back, newcomers at the front.
	var order: Array = players.values()
	order.sort_custom(func(a: Rec, b: Rec) -> bool:
		if a.points != b.points:
			return a.points < b.points
		return a.id < b.id)
	var grid: Array = []
	for i in range(order.size()):
		var r: Rec = order[i]
		grid.append(r.id)
		r.in_race = true
		r.finished = false
		r.finish_time = 0.0
		r.finish_order = 0
		r.projected = false
		r.place = 0
		r.gained = 0
		r.falls = 0
		r.starved = 0
		P.place(r.st, course, course.grid(i), i)
		r.st.frozen = true
	_finishers = 0
	_first_finish = -1.0
	_humans_home = -1.0
	race_time = 0.0
	tick = 0
	setup = _make_setup(grid)
	Net.broadcast([Proto.MB_SETUP, setup])
	phase = Phase.COUNTDOWN
	left = COUNTDOWN_TIME
	_send_flow()
	print("[marble-host] countdown on %s %s, geometry %s (course %d/%d, %d marbles)" % [course_id, course.name, setup.geo, round, rounds, grid.size()])

func _go() -> void:
	phase = Phase.RACING
	race_time = 0.0
	left = course.par * TIME_LIMIT
	stats.courses += 1
	for r: Rec in racers():
		r.st.frozen = false
	_send_flow()

func _check_end() -> void:
	if phase != Phase.RACING:
		return
	var running := 0
	var humans_running := 0
	for r: Rec in racers():
		if not r.finished:
			running += 1
			if not r.bot:
				humans_running += 1
	if running == 0:
		_end_course()
		return
	if humans_running == 0 and _first_finish >= 0.0:
		if _humans_home < 0.0:
			_humans_home = race_time
		elif race_time - _humans_home > BOT_GRACE:
			_end_course()

func _end_course() -> void:
	if phase != Phase.RACING:
		return
	_project_bots()
	_rank()
	var list := racers()
	list.sort_custom(func(a: Rec, b: Rec) -> bool: return a.place < b.place)
	var rows: Array = []
	for r: Rec in list:
		r.gained = POINTS[r.place - 1] if r.place - 1 < POINTS.size() else 0
		if not r.finished and not r.projected:
			r.gained = int(r.gained / 2.0)
		r.points += r.gained
		var timed := r.finished or r.projected
		rows.append([r.id, r.name, r.color, r.bot, r.place, r.finish_time if timed else 0.0, not timed, r.gained, r.points, r.falls, r.projected])
	var final := round >= rounds
	var standings := _standings()
	Net.broadcast([Proto.MB_RESULTS, rows, standings, final])
	phase = Phase.RESULTS
	left = FINAL_TIME if final else RESULTS_TIME
	_send_flow()
	var line := []
	for rw: Array in rows:
		line.append("%d.%s%s %s +%d=%d" % [rw[4], rw[1], "(bot)" if rw[3] else "", "DNF" if rw[6] else ("~%.2f" % rw[5] if rw[10] else "%.2f" % rw[5]), rw[7], rw[8]])
	print("[marble-host] results %s (%d/%d): %s" % [course_id, round, rounds, ", ".join(line)])
	if final:
		stats.matches += 1
		print("[marble-host] match winner: %s (%d points)" % [standings[0][1], standings[0][3]])

## Bots still rolling at the end: the time their pace so far projects for
## the rest of the course, in that order after everyone home.
func _project_bots() -> void:
	var order := _finishers
	var rolling: Array = []
	for r: Rec in racers():
		if r.bot and not r.finished:
			var done := course.dist[clampi(r.st.idx, 0, course.dist.size() - 1)]
			var pace := maxf(PROJECT_MIN_SPEED, done / maxf(1.0, race_time))
			r.finish_time = maxf(race_time + 0.1, race_time + (course.length() - done) / pace)
			r.projected = true
			rolling.append(r)
	rolling.sort_custom(func(a: Rec, b: Rec) -> bool: return a.finish_time < b.finish_time)
	for r: Rec in rolling:
		order += 1
		r.finish_order = order

func _standings() -> Array:
	var by: Array = players.values()
	by.sort_custom(func(a: Rec, b: Rec) -> bool:
		if a.points != b.points:
			return a.points > b.points
		return a.place < b.place)
	var out: Array = []
	for r: Rec in by:
		out.append([r.id, r.name, r.color, r.points, r.bot])
	return out

func _next_course() -> void:
	if round >= rounds:
		round = 1
		for r: Rec in players.values():
			r.points = 0
		# A new match: fresh courses again.
		if CourseGen.is_generated(str(match_ids[0])):
			match_ids = CourseDefs.match_courses(rounds, true)
		# And the bots' level as it stands now (a quick match won steps the
		# ladder up between matches).
		var level := MarbleConfig.bot_level()
		var swapped := 0
		for r: Rec in players.values():
			if r.bot and r.brain != null and r.brain.skill != level:
				r.brain = MarbleBot.new(level, _rng.randi())
				swapped += 1
		if swapped > 0:
			print("[marble-host] new match: %d bots now at skill %d" % [swapped, level])
	else:
		round += 1
	_change_course(str(match_ids[(round - 1) % match_ids.size()]))
	_start_countdown()

func _change_course(id: String) -> void:
	course_id = id
	course = CourseDefs.build(id)
	scene.call("change_course", id)

func standings_now() -> Array:
	return _standings()

## Summary for --quit-after runs.
func summary() -> String:
	var starved := 0
	for r: Rec in players.values():
		if not r.bot:
			starved += r.starved
	return "courses %d matches %d finishes %d falls %d knocks %d inputs %d starved %d skipped %d" % [
		stats.courses, stats.matches, stats.finishes, stats.falls, stats.knocks, stats.inputs, stats.starved, stats.skipped]
