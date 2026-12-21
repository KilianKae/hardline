class_name GolfServer
extends RefCounted
## The Puttline host's authority (lives on the host's golf scene): seats up
## to 8 golfers (bots fill the seats the menu asked for), rolls every ball in
## a GolfSim (balls knock each other, so only the host simulates), takes
## putts as angle + power, keeps the scorecard and runs the match:
## WARMUP (practice putts on the practice green, or on hole 1 of a classic
## course; people join) -> INTRO (the
## hole's card, balls on the tee) -> PLAY (everyone putts at once, against
## the hole's clock; once more than half are down the clock drops to HURRY)
## -> HOLE_OVER (the scorecard) -> ... after the last hole RESULTS (the
## podium) -> the next match.
##
## The holes come from a GolfPlan: by default a course generated from a
## fresh seed every match, laid out and judged in the background (the next
## match's course during the podium). If a hole is not ready yet the warm-up
## or the scorecard simply waits for it.
##
## Remote players send G_SHOT once their ball rests (stroke number dedupes
## a resend) and G_AIM while aiming so everyone sees their line. The host's
## own player is read from this machine; bots think here within a time
## budget per tick. Snapshots 30 times a second, events reliably with their
## host time.

enum Phase { WARMUP, INTRO, PLAY, HOLE_OVER, RESULTS }

const WARMUP_TIME := 10.0
const WARMUP_SOLO := 1.0
const JOIN_EXTEND := 7.0
const INTRO_TIME := 2.4
const HOLE_OVER_TIME := 5.0
const RESULTS_TIME := 15.0
const HURRY := 20.0
const SNAP_INTERVAL := 1.0 / 30.0
const FLOW_INTERVAL := 1.0
## Bots' rolling budget per tick, all together (microseconds).
const BOT_BUDGET_US := 3500
const MAX_PLAYERS := 8
const BOT_NAMES := ["Birdie", "Wedge", "Divot", "Bogey", "Caddie", "Dimple", "Chip", "Mulligan", "Fairway", "Putter", "Tee", "Links"]
## Snapshot row flags.
const R_CHARGING := 1
const R_BOT := 2

class Rec:
	var id := 0
	var name := ""
	var bot := false
	var local := false
	var color := -1
	var color_pref := -1
	## Strokes per hole of this match (-1 not played yet).
	var scores := PackedInt32Array()
	var aim := 0.0
	var power := 0.0
	var charging := false
	var aim_seq := -1
	var heard := 0.0
	var rejected := 0

var golf: Node
var sim: GolfSim
var field: GolfField
var plan: GolfPlan
var next_plan: GolfPlan
## Warm-up on the practice green (generated courses).
var practice := false
var hole_no := 0
var players := {}
var bots := {}  # id -> GolfBot
var phase := Phase.WARMUP
var left := WARMUP_TIME
var match_no := 1
var hurried := false
var _seq := 0
var _snap_in := 0.0
var _flow_in := 0.0
var _bot_turn := 0
var _rng := RandomNumberGenerator.new()
var stats := {"holes": 0, "matches": 0, "putts": 0, "sunk": 0, "splashes": 0, "knocks": 0, "timeouts": 0, "rejected": 0, "aces": 0}

func _init(g: Node) -> void:
	golf = g
	_rng.randomize()
	GolfConfig.ensure()
	plan = GolfConfig.take_warm_course()
	if plan != null:
		print("[golf-host] course %d: hole 1 %s while the menu was open" % [plan.seed, "laid out" if plan.ready(0) else "being laid out"])
	else:
		plan = _make_plan(GolfConfig.seed)
	hole_no = clampi(GolfConfig.start_hole, 0, plan.count - 1)
	plan.first = hole_no
	plan.start()
	if GolfConfig.warmup >= 0.0:
		left = GolfConfig.warmup
	if plan.is_generated():
		practice = true
		_load(_practice_green())
	else:
		_load_hole()
	sim.open = true

func _make_plan(want_seed := 0) -> GolfPlan:
	if GolfConfig.course != "gen" and GolfCourses.has(GolfConfig.course):
		return GolfPlan.classic(GolfConfig.course, GolfConfig.quick)
	var sd := want_seed if want_seed > 0 else (_rng.randi() & 0x3fffffff) + 1
	return GolfPlan.generated(sd, GolfConfig.quick)

static func _practice_green() -> GolfHole:
	var h := GolfCourses.build("first_light")
	h.name = "Practice Green"
	return h

## The host is closing: stop laying out courses.
func close() -> void:
	plan.stop()
	if next_plan != null:
		next_plan.stop()

static func now() -> float:
	return Net.now()

func hole() -> GolfHole:
	return sim.hole

func _load_hole() -> void:
	practice = false
	_load(plan.build(hole_no))

func _load(h: GolfHole) -> void:
	var ids: Array = sim.balls.keys() if sim != null else []
	var old_slots: Dictionary = sim.slots.duplicate() if sim != null else {}
	sim = GolfSim.new(h)
	sim.collisions = not GolfConfig.pure_golf
	field = GolfField.new(h)
	# Same tee spots as before, so nobody hops around between holes.
	ids.sort_custom(func(a: int, b: int) -> bool: return int(old_slots.get(a, 9)) < int(old_slots.get(b, 9)))
	for id: int in ids:
		sim.add_ball(id)
	for id: int in players:
		if not sim.balls.has(id):
			sim.add_ball(id)
	for id: int in bots:
		bots[id] = GolfBot.new(id, GolfConfig.bot_skill(), _rng.randi())

# --- Roster -------------------------------------------------------------------------

func handle(from: int, msg: Array) -> void:
	match int(msg[0]):
		Proto.HELLO: _on_hello(from, str(msg[2]))
		Proto.G_SHOT: _on_shot(from, msg)
		Proto.G_AIM: _on_aim(from, msg)
		Proto.G_LOOK: _on_look(from, int(msg[1]))

func add_local(id: int, pname: String) -> void:
	_join(id, pname, false, true, Settings.color_pref)
	fill_bots()
	_send_setup()

## A couch guest at the host's screen (GolfSeat reads their device).
func add_guest(pname: String) -> int:
	if humans() >= MAX_PLAYERS:
		return 0
	var id := Net.free_bot_id()
	Net.add_bot(id)
	_join(id, pname, false, true, -1)
	fill_bots()
	_send_setup()
	return id

func humans() -> int:
	var n := 0
	for r: Rec in players.values():
		if not r.bot:
			n += 1
	return n

func _on_hello(from: int, pname: String) -> void:
	if players.has(from):
		return
	if humans() >= MAX_PLAYERS:
		Net.refuse(from, "Every tee is taken")
		return
	Net.accept(from)
	# Mid-match a bot hands over its ball and scorecard.
	var heir: Rec = null
	if phase != Phase.WARMUP:
		for r: Rec in players.values():
			if r.bot:
				heir = r
	var rec := _join(from, Settings.clean_name(pname), false, false, -1, heir)
	if heir == null:
		fill_bots()
	if phase == Phase.WARMUP:
		left = maxf(left, JOIN_EXTEND)
	_send_setup()
	_send_flow()
	_welcome(rec)

func _join(id: int, pname: String, bot: bool, local: bool, color_pref: int, heir: Rec = null) -> Rec:
	var rec := Rec.new()
	rec.id = id
	rec.name = pname
	rec.bot = bot
	rec.local = local
	rec.color_pref = color_pref
	rec.heard = now()
	rec.scores.resize(plan.count)
	rec.scores.fill(-1)
	if heir != null:
		rec.scores = heir.scores.duplicate()
		var ball: GolfPhysics.Ball = sim.balls.get(heir.id)
		var slot: int = sim.slots.get(heir.id, 0)
		_drop(heir.id)
		if ball != null:
			ball.id = id
			sim.balls[id] = ball
			sim.slots[id] = slot
	else:
		# Holes already played count as picked up.
		for i in range(hole_no if phase != Phase.WARMUP else 0):
			rec.scores[i] = plan.limit(i) + 1
		if phase == Phase.HOLE_OVER and hole_no < rec.scores.size():
			rec.scores[hole_no] = sim.hole.limit + 1
	players[id] = rec
	_assign_color(rec)
	if not sim.balls.has(id):
		var b := sim.add_ball(id)
		if phase == Phase.HOLE_OVER or phase == Phase.RESULTS:
			b.state = GolfPhysics.State.OUT
	if bot:
		bots[id] = GolfBot.new(id, GolfConfig.bot_skill(), _rng.randi())
	print("[golf-host] %s%s joined (%d players)" % [pname, " (bot)" if bot else "", players.size()])
	return rec

func _welcome(rec: Rec) -> void:
	Net.send_to(rec.id, [Proto.WELCOME, rec.id, Proto.PROTOCOL, {"game": "golf", "setup": setup(), "phase": phase, "left": left, "you": rec.id}])

func remove_player(id: int) -> void:
	var rec: Rec = players.get(id)
	if rec == null:
		return
	if phase == Phase.WARMUP:
		_drop(id)
		fill_bots()
	else:
		# A bot finishes the round with the leaver's ball and card.
		var b := _add_bot(rec)
		b.color = rec.color
	_send_setup()

func _drop(id: int) -> void:
	var rec: Rec = players.get(id)
	players.erase(id)
	bots.erase(id)
	sim.remove_ball(id)
	if rec != null and (rec.bot or rec.local):
		Net.remove_bot(id)
	Net.broadcast([Proto.LEFT, id])

func fill_bots() -> void:
	var want := clampi(GolfConfig.bots, 0, MAX_PLAYERS - humans())
	var list: Array = []
	for r: Rec in players.values():
		if r.bot:
			list.append(r)
	while list.size() > want:
		var b: Rec = list.pop_back()
		_drop(b.id)
	while list.size() < want:
		list.append(_add_bot())

func _add_bot(heir: Rec = null) -> Rec:
	var id := Net.free_bot_id()
	Net.add_bot(id)
	return _join(id, _bot_name() if heir == null else heir.name, true, false, -1, heir)

func _bot_name() -> String:
	var used := {}
	for r: Rec in players.values():
		used[r.name.to_lower()] = true
	var names: Array = BOT_NAMES.duplicate()
	names.shuffle()
	for n: String in names:
		if not used.has(n.to_lower()):
			return n
	return "Bot%d" % (players.size() + 1)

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
			return
	if rec.color >= 0 and not used.has(rec.color):
		return
	for i in range(n):
		if not used.has(i):
			rec.color = i
			return
	rec.color = players.size() % n

func _on_look(from: int, color: int) -> void:
	var rec: Rec = players.get(from)
	if rec == null:
		return
	rec.color_pref = clampi(color, -1, Player.COLORS.size() - 1)
	if rec.color_pref >= 0 and rec.color != rec.color_pref:
		rec.color = -1
	_assign_color(rec)
	_send_setup()

# --- Putts -------------------------------------------------------------------------

func _on_shot(from: int, msg: Array) -> void:
	var rec: Rec = players.get(from)
	if rec == null or rec.bot or rec.local:
		return
	rec.heard = now()
	var b: GolfPhysics.Ball = sim.balls.get(from)
	if b == null or int(msg[1]) != hole_no or int(msg[2]) != b.strokes:
		rec.rejected += 1
		stats.rejected += 1
		return
	shoot(from, float(msg[3]), float(msg[4]))

func _on_aim(from: int, msg: Array) -> void:
	var rec: Rec = players.get(from)
	if rec == null or rec.bot or rec.local:
		return
	var seq := int(msg[1])
	if seq <= rec.aim_seq:
		return
	rec.aim_seq = seq
	rec.heard = now()
	rec.aim = float(msg[2])
	rec.power = clampf(float(msg[3]), 0.0, 1.0)
	rec.charging = int(msg[4]) != 0

## A putt (local players call this directly).
func shoot(id: int, angle: float, power: float) -> bool:
	var ok := sim.shoot(id, angle, power)
	if ok:
		stats.putts += 1
		var rec: Rec = players.get(id)
		if rec != null:
			rec.charging = false
			rec.power = 0.0
			rec.aim = angle
	return ok

## The host's own aim, shown to everyone.
func local_aim(id: int, angle: float, power: float, charging: bool) -> void:
	var rec: Rec = players.get(id)
	if rec != null:
		rec.aim = angle
		rec.power = power
		rec.charging = charging

# --- Tick ----------------------------------------------------------------------------

func tick(dt: float) -> void:
	for line: String in plan.take_log():
		print(line)
	if next_plan != null:
		for line: String in next_plan.take_log():
			print(line)
	_think_bots(dt)
	sim.step(dt)
	for ev: Array in sim.drain_events():
		_count(ev)
		Net.broadcast([Proto.G_EVENT, ev[0], ev[1], ev[2], ev[3], now()])
	_snap_in -= dt
	if _snap_in <= 0.0:
		_snap_in = SNAP_INTERVAL
		_send_snapshot()
	_flow_in -= dt
	if _flow_in <= 0.0:
		_send_flow()
	match phase:
		Phase.WARMUP:
			if humans() <= 1:
				left = minf(left, WARMUP_SOLO if GolfConfig.warmup < 0.0 else GolfConfig.warmup)
			left -= dt
			if left <= 0.0:
				if plan.ready(clampi(GolfConfig.start_hole, 0, plan.count - 1)):
					_new_match()
				else:
					left = 0.0  # hole 1 is still being laid out
		Phase.INTRO:
			left -= dt
			if left <= 0.0:
				phase = Phase.PLAY
				sim.open = true
				left = sim.hole.time_limit
				hurried = false
				_send_flow()
		Phase.PLAY:
			left -= dt
			if not hurried and sim.done_count() * 2 > sim.balls.size() and sim.balls.size() > 1 and left > HURRY:
				hurried = true
				left = HURRY
				_send_flow()
			if sim.all_done():
				_hole_over()
			elif left <= 0.0:
				sim.time_out()
				stats.timeouts += 1
				for ev: Array in sim.drain_events():
					_count(ev)
					Net.broadcast([Proto.G_EVENT, ev[0], ev[1], ev[2], ev[3], now()])
				_hole_over()
		Phase.HOLE_OVER:
			left -= dt
			if left <= 0.0:
				if hole_no + 1 >= plan.count:
					_results()
				elif plan.ready(hole_no + 1):
					hole_no += 1
					_intro()
				else:
					left = 0.0  # the next hole is still being laid out
		Phase.RESULTS:
			left -= dt
			if left <= 0.0:
				_new_match()

func _think_bots(dt: float) -> void:
	var ids: Array = bots.keys()
	if ids.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	for k in range(ids.size()):
		var id: int = ids[(k + _bot_turn) % ids.size()]
		var bot: GolfBot = bots[id]
		var spare := maxi(0, BOT_BUDGET_US - (Time.get_ticks_usec() - t0))
		var shot := bot.think(sim, field, dt, spare)
		var rec: Rec = players.get(id)
		if rec != null:
			rec.aim = bot.aim
			rec.power = bot.power
			rec.charging = bot.charging
		if not shot.is_empty():
			shoot(id, float(shot[0]), float(shot[1]))
	_bot_turn += 1

func _count(ev: Array) -> void:
	if phase == Phase.WARMUP:
		return  # practice putts are not the match
	match int(ev[0]):
		GolfPhysics.Ev.SINK:
			stats.sunk += 1
			if int(ev[2]) == 1:
				stats.aces += 1
		GolfPhysics.Ev.SPLASH: stats.splashes += 1
		GolfPhysics.Ev.KNOCK: stats.knocks += 1

## Host: start now (warm-up), or the rematch now (results).
func skip() -> void:
	if phase == Phase.WARMUP or phase == Phase.RESULTS:
		left = 0.0

func _new_match() -> void:
	if next_plan != null:
		if not next_plan.ready(0):
			left = 0.0  # the next course's first hole is still being laid out
			return
		plan.stop()
		plan = next_plan
		next_plan = null
		Lan.game_map = plan.title() + (" (quick)" if plan.quick else "")
	hole_no = clampi(GolfConfig.start_hole, 0, plan.count - 1) if match_no == 1 else 0
	# A quick game's bots follow the ladder: a win last match brings sharper bots now.
	for bot: GolfBot in bots.values():
		bot.skill = GolfConfig.bot_skill()
	if GolfConfig.quick_play:
		print("[golf-ladder] match %d: %d bots on %s" % [match_no, bots.size(), ["easy", "normal", "hard"][GolfConfig.bot_skill()]])
	for r: Rec in players.values():
		r.scores.resize(plan.count)
		r.scores.fill(-1)
	fill_bots()
	_intro()

func _intro() -> void:
	_load_hole()
	sim.open = false
	phase = Phase.INTRO
	left = INTRO_TIME
	hurried = false
	_send_setup()
	_send_flow()
	print("[golf-host] hole %d/%d %s (par %d) match %d: %d balls" % [hole_no + 1, plan.count, sim.hole.name, sim.hole.par, match_no, sim.balls.size()])

func _hole_over() -> void:
	stats.holes += 1
	for id: int in players:
		var r: Rec = players[id]
		if hole_no < r.scores.size():
			r.scores[hole_no] = sim.score_of(id)
	phase = Phase.HOLE_OVER
	left = HOLE_OVER_TIME
	sim.open = false
	_send_setup()
	_send_flow()
	var parts: Array = []
	for r: Rec in players.values():
		parts.append("%s %d" % [r.name, r.scores[hole_no]])
	print("[golf-host] hole %d done at %.1fs: %s" % [hole_no + 1, sim.time, ", ".join(parts)])

func total(r: Rec) -> int:
	var t := 0
	for s in r.scores:
		if s > 0:
			t += s
	return t

func par_played(r: Rec) -> int:
	var p := 0
	for i in range(r.scores.size()):
		if r.scores[i] > 0:
			p += plan.par(i)
	return p

func ranking() -> Array:
	var list: Array = players.values()
	list.sort_custom(func(a: Rec, b: Rec) -> bool:
		if total(a) != total(b):
			return total(a) < total(b)
		if _sunk(a) != _sunk(b):
			return _sunk(a) > _sunk(b)
		var cb := GolfSim.countback(a.scores, b.scores)
		return cb < 0 if cb != 0 else a.id < b.id)
	return list

func _sunk(r: Rec) -> int:
	var n := 0
	for i in range(r.scores.size()):
		if r.scores[i] > 0 and r.scores[i] <= plan.limit(i):
			n += 1
	return n

func _results() -> void:
	stats.matches += 1
	var rows: Array = []
	for r: Rec in ranking():
		rows.append([r.id, r.name, r.color, r.bot, total(r), total(r) - par_played(r), _sunk(r)])
	Net.broadcast([Proto.G_RESULTS, rows])
	phase = Phase.RESULTS
	left = RESULTS_TIME
	match_no += 1
	# The next match's course, laid out while the podium is up.
	next_plan = _make_plan()
	next_plan.start()
	_send_flow()
	if rows.size() > 1 and int(rows[0][4]) == int(rows[1][4]):
		var ra: Rec = players[int(rows[0][0])]
		var rb: Rec = players[int(rows[1][0])]
		var k := GolfSim.countback_hole(ra.scores, rb.scores)
		print("[golf-host] tie on %d strokes: %s" % [int(rows[0][4]), "more holes holed" if int(rows[0][6]) != int(rows[1][6]) else
			("countback on hole %d (%d to %d)" % [k + 1, ra.scores[k], rb.scores[k]] if k >= 0 else "level on every hole: shared")])
	print("[golf-host] match won by %s (%s)" % [rows[0][1] if not rows.is_empty() else "nobody",
		", ".join(rows.map(func(r: Array) -> String: return "%s %d" % [r[1], r[4]]))])

# --- Setup and snapshots --------------------------------------------------------------

func setup() -> Dictionary:
	var roster: Array = []
	for r: Rec in players.values():
		roster.append([r.id, r.name, r.color, r.bot, r.scores])
	return {"plan": plan.to_wire(), "practice": practice, "hole": hole_no,
		"match": match_no, "roster": roster, "hurried": hurried, "pure_golf": GolfConfig.pure_golf}

func _send_setup() -> void:
	Net.broadcast([Proto.G_SETUP, setup()])

func _send_flow() -> void:
	_flow_in = FLOW_INTERVAL
	Net.broadcast([Proto.G_FLOW, phase, maxf(left, 0.0), int(hurried)])

## Ball rows as the snapshot carries them (the host draws these too).
func rows() -> Array:
	var out: Array = []
	for id: int in sim.balls:
		var b: GolfPhysics.Ball = sim.balls[id]
		var rec: Rec = players.get(id)
		var f := 0
		var aim := 0.0
		var pw := 0.0
		if rec != null:
			aim = rec.aim
			pw = rec.power
			if rec.charging:
				f |= R_CHARGING
			if rec.bot:
				f |= R_BOT
		out.append([id, b.pos, b.z, b.state, b.strokes, aim, pw, f])
	return out

func _send_snapshot() -> void:
	_seq += 1
	Net.broadcast([Proto.G_SNAP, _seq, now(), sim.time, rows()], false)

func summary() -> String:
	return "matches %d holes %d putts %d sunk %d aces %d splashes %d knocks %d timeouts %d rejected %d players %d" % [
		stats.matches, stats.holes, stats.putts, stats.sunk, stats.aces, stats.splashes, stats.knocks, stats.timeouts, stats.rejected, players.size()]
