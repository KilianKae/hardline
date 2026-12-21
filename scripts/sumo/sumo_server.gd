class_name SumoServer
extends RefCounted
## The Edgeline host's authority (lives on the host's sumo scene; hears
## players only through Net messages, its own and its couch guests' through
## the loopback). The pattern is Dropline's MarbleServer: the host simulates
## every marble (only one machine may decide a knock), players send numbered
## pushes at 60 Hz (each packet repeats the last few), the host uses one per
## player per tick in order and acknowledges the last one in every snapshot,
## so a client can rewind its predicted marble and replay the rest.
##
## Phases: WARMUP (roll and shove on the ring while people join; falling
## puts you back) -> COUNTDOWN (held at the start spots) -> FIGHT (last
## marble standing; the edge crumbles in) -> ROUND_END -> the next round's
## COUNTDOWN ... the first to `need` round wins takes the match: MATCH_END
## (the podium), then a new match.

enum Phase { WARMUP, COUNTDOWN, FIGHT, ROUND_END, MATCH_END }

const P := preload("res://scripts/sumo/sumo_physics.gd")
const WARMUP_TIME := 10.0
const WARMUP_SOLO := 2.5
const JOIN_EXTEND := 7.0
const COUNTDOWN_TIME := 3.0
const ROUND_END_TIME := 3.6
const MATCH_END_TIME := 11.0
## The ring is gone by SHRINK_END; a round still undecided this long after is a draw.
const OVERTIME := 6.0
## Warm-up: seconds from falling to being put back.
const RESPAWN := 1.0
const GHOST := 1.2
## A fall this soon after a knock counts as that knocker's KO.
const KO_WINDOW := 3.0
const SNAP_TICKS := 2
const FLOW_INTERVAL := 1.0
const INPUT_BACKLOG := 6
const INPUT_KEEP := 3
const BUMP_LOUD := 3.5
const BOT_NAMES := ["Boulder", "Pebble", "Taw", "Onyx", "Cobalt", "Quartz", "Mica", "Jasper", "Flint", "Opal", "Shale", "Agate", "Basalt", "Garnet"]

class Rec:
	var id := 0
	var name := ""
	var bot := false
	var guest := false
	var color := -1
	var color_pref := -1
	var pattern := 0
	var in_round := false
	var st := SumoPhysics.SumoState.new()
	var brain: SumoBot
	var inputs := {}
	var ack := -1
	var last_push := Vector2.ZERO
	var starved := 0
	var wins := 0
	var kos := 0
	var falls := 0
	var place := 0
	var out_time := -1.0
	var respawn_in := -1.0
	## Last knock: who, and when (round clock).
	var hit_by := -1
	var hit_at := -100.0

var scene: Node
var arena: SumoArena
var arena_id := ""
var order: Array = []
var round := 1
var need := 5
var players := {}
var phase := Phase.WARMUP
var left := WARMUP_TIME
var round_time := 0.0
## round_time when the round came down to two marbles (-1: not yet).
var duel_at := -1.0
## Arena clock in ticks (snapshots carry it).
var tick := 0
var setup := {}
var started := 0
var _snap_in := 0
var _flow_in := 0.0
var _bump_cool := {}
var _rng := RandomNumberGenerator.new()
var _next_seed := 0
var _size := 1
## How long the last ring took to build (ms).
var gen_ms := 0.0
## Someone besides this machine's player played in this match (no ladder).
var _had_people := false
## The ladder's new level after a quick match (-1: none reported).
var ladder_level := -1
var _task := -1
var _pre: SumoArena
var _pre_size := -1
var _pre_id := ""
var _pre_seed := 0
## The last rings' looks ([shape, theme]), so the next one differs (round 5:
## Halo after Halo, and six ice-blue rings in fourteen).
var _recent: Array = []
var _pre_avoid: Array = []
const RECENT := 2
const VARY_TRIES := 10
## Ring-center pickups: 1 = Dash Reset, 2 = Heavy Iron weight boost.
const PICKUP_DASH := 1
const PICKUP_IRON := 2
const PICKUP_FIRST := 10.0
const PICKUP_EVERY := 14.0
const PICKUP_RADIUS := 1.2
const IRON_TIME := 6.0
var pickup_kind := 0
var pickup_pos := Vector2.ZERO
var _next_pickup := PICKUP_FIRST
var _pickup_seq := 0
var stats := {"rounds": 0, "matches": 0, "outs": 0, "kos": 0, "knocks": 0, "rams": 0, "dashes": 0, "inputs": 0, "starved": 0, "skipped": 0, "draws": 0, "round_time": 0.0}

func _init(s: Node) -> void:
	scene = s
	_rng.randomize()
	SumoConfig.ensure()
	need = SumoConfig.match_wins()
	_new_order()
	if SumoArena.has(SumoConfig.first_arena):
		order.erase(SumoConfig.first_arena)
		order.push_front(SumoConfig.first_arena)
	arena_id = order[0]
	_next_seed = SumoConfig.first_seed if SumoConfig.first_seed >= 0 else _rng.randi() % 1000000
	# The warm-up ring is a large one (friends drop in).
	_make_arena(2, false)
	setup = _make_setup([])
	left = SumoConfig.warmup if SumoConfig.warmup > 0.0 else WARMUP_TIME

func _new_order() -> void:
	if SumoConfig.rings == "classic":
		order = SumoArena.ids()
		order.shuffle()
	else:
		order = [SumoArena.GEN]

## Builds this round's ring: a generated one for this many marbles (a new
## seed each time), or the classic one in turn. Logs how long it took.
func _make_arena(size: int, crumble: bool) -> void:
	var t0 := Time.get_ticks_usec()
	var got: SumoArena = null
	if _task >= 0:
		# Built on a worker during the results (or the end of the warm-up).
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		if _pre != null and _pre_size == size and _pre_id == arena_id:
			got = _pre
		_pre = null
	if got == null:
		got = _varied(arena_id, _next_seed, size, _recent)
		stats.gen_sync = int(stats.get("gen_sync", 0)) + 1
	_next_seed = _step_seed(got.arena_seed)
	if got.variant == SumoArena.GEN:
		_recent.append(look_of(got))
		while _recent.size() > RECENT:
			_recent.pop_front()
	got.set_crumble(crumble)
	arena = got
	_size = size
	gen_ms = (Time.get_ticks_usec() - t0) / 1000.0
	stats.gen_ms_max = maxf(float(stats.get("gen_ms_max", 0.0)), gen_ms)

## Waits for a ring still being built (the scene is going).
func shutdown() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

## Starts building the next round's ring on a worker thread.
func _pregen(size: int) -> void:
	if _task >= 0:
		return
	_pre = null
	_pre_size = size
	_pre_id = arena_id if phase == Phase.WARMUP else _next_id()
	_pre_seed = _next_seed
	_pre_avoid = _recent.duplicate(true)
	_task = WorkerThreadPool.add_task(_build_pre)

func _build_pre() -> void:
	_pre = _varied(_pre_id, _pre_seed, _pre_size, _pre_avoid)

static func _step_seed(s: int) -> int:
	return (s * 7 + 7919) % 1000003

## A ring's look for the variety check: its shape family and its theme.
static func look_of(a: SumoArena) -> Array:
	var sh: Dictionary = a.plan.get("shape", {})
	var shape := "hole" if float(sh.get("hole", 0.0)) > 0.0 else "%s%d" % [str(sh.get("type", "")), int(sh.get("k", 0))]
	return [shape, str(a.plan.get("theme", ""))]

## The ring for `seed_v`, or for the next seeds in turn if it looks like one
## of `avoid` (same shape family or same theme). Clients rebuild it from the
## seed it ends up with, sent in SU_SETUP as always.
static func _varied(id: String, seed_v: int, size: int, avoid: Array) -> SumoArena:
	var a := SumoArena.make(id, seed_v, true, size)
	if id != SumoArena.GEN:
		return a
	var s := seed_v
	for i in range(VARY_TRIES):
		var look := look_of(a)
		var clash := false
		for old: Array in avoid:
			if old[0] == look[0] or old[1] == look[1]:
				clash = true
		if not clash:
			return a
		s = _step_seed(s)
		a = SumoArena.make(id, s, true, size)
	return a

## The ring id the next round uses.
func _next_id() -> String:
	var at := order.find(arena_id)
	return order[(at + 1) % order.size()]

func _make_setup(spawn: Array) -> Dictionary:
	return {"arena": arena_id, "seed": arena.arena_seed, "round": round, "need": need,
		"spawn": PackedInt64Array(spawn), "crumble": arena.crumble, "size": _size, "gen": SumoGen.VERSION, "attempt": arena.gen_attempt,
		"hash": arena.geometry_hash(), "name": arena.name}

# --- Roster ---------------------------------------------------------------------------

func handle(from: int, msg: Array) -> void:
	match int(msg[0]):
		Proto.HELLO: _on_hello(from, str(msg[2]))
		Proto.SU_INPUT: _on_input(from, int(msg[1]), msg[2])
		Proto.SU_LOOK: _on_look(from, int(msg[1]), int(msg[2]))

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
		rec.pattern = (SumoConfig.pattern + i + 1) % MarbleConfig.PATTERNS.size()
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
		Net.refuse(from, "The ring is full")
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
	if not bot and id != Net.local_id:
		_had_people = true
	if id == Net.local_id:
		rec.color_pref = Settings.color_pref
		rec.pattern = SumoConfig.pattern
	elif bot:
		rec.pattern = _rng.randi() % MarbleConfig.PATTERNS.size()
		rec.brain = SumoBot.new(SumoConfig.bot_skill(), _rng.randi())
	_assign_color(rec)
	# Warm-up: everyone rolls at once. Mid-match arrivals watch until the next round.
	rec.in_round = phase == Phase.WARMUP
	P.place(rec.st, arena.spawn(players.size(), Net.MAX_PLAYERS))
	rec.st.ghost = GHOST
	players[id] = rec
	if not bot and not guest:
		Net.send_to(id, [Proto.WELCOME, id, Proto.PROTOCOL, _full_state(id)])
	Net.broadcast([Proto.JOINED, id, rec.name, rec.color, bot], true, id)
	Net.broadcast([Proto.SU_LOOK_SET, id, rec.color, rec.pattern], true, id)
	print("[sumo-host] %s%s joined (%d players)" % [pname, " (bot)" if bot else "", players.size()])
	return rec

func _full_state(id: int) -> Dictionary:
	var roster: Array = []
	for r: Rec in players.values():
		roster.append([r.id, r.name, r.color, r.pattern, r.bot, r.in_round, r.wins, r.kos])
	return {
		"game": "sumo", "setup": setup, "phase": phase, "left": left, "round_time": round_time,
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
	var setting := SumoConfig.bot_count()
	var want := Net.MAX_PLAYERS - humans if setting == SumoConfig.FILL else setting
	want = clampi(want, 0, maxi(0, Net.MAX_PLAYERS - humans))
	# Alone with "no bots", a round would end the moment it starts: one bot
	# stays until a friend is in.
	if humans == 1:
		want = maxi(want, 1)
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
			Net.broadcast([Proto.SU_LOOK_SET, holder.id, holder.color, holder.pattern])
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
	Net.broadcast([Proto.SU_LOOK_SET, from, rec.color, rec.pattern])

# --- Inputs (Dropline's scheme) ---------------------------------------------------------

## SU_INPUT: triples (x, z, buttons), oldest first, the last one is `seq`.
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
		rec.inputs[s] = [push.limit_length(1.0), int(data[k * 3 + 2]) & P.BTN_DASH]
	if rec.inputs.size() > 64:
		_trim(rec, INPUT_KEEP)

## The next input in order; a missing one is skipped; none queued repeats
## the last push (never a dash) and leaves `ack` alone.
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

func fighters() -> Array:
	var out: Array = []
	for r: Rec in players.values():
		if r.in_round:
			out.append(r)
	return out

## The sudden-death share of knocks now (SumoPhysics.sudden).
func sudden_share() -> float:
	if phase != Phase.FIGHT or duel_at < 0.0:
		return 0.0
	return P.sudden(round_time - duel_at)

func alive_count() -> int:
	var n := 0
	for r: Rec in fighters():
		if not r.st.out:
			n += 1
	return n

## One host tick (60 Hz): inputs, physics, knocks, falls, phases, snapshots.
func tick_once(dt: float) -> void:
	tick += 1
	var t := tick * P.DT
	arena.update(t)
	var list := fighters()
	var states: Array = []
	var by_id := {}
	for r: Rec in list:
		states.append(r.st)
		by_id[r.id] = r.st
	for r: Rec in list:
		var push := Vector2.ZERO
		var buttons := 0
		if r.bot:
			var rivals := by_id.duplicate()
			rivals.erase(r.id)
			var out: Array = r.brain.think(r.st, arena, rivals, t, dt)
			push = out[0]
			buttons = int(out[1])
		else:
			var inp := _next_input(r)
			push = inp[0]
			buttons = int(inp[1])
		r.st.frozen = phase == Phase.COUNTDOWN
		if phase == Phase.COUNTDOWN or phase == Phase.MATCH_END:
			buttons = 0
		P.step(r.st, push, dt, arena, t, buttons)
		_events(r)
	_step_pickups(list, t)
	var hits := P.knock_all(states, sudden_share())
	stats.knocks += hits.size()
	for key: Variant in _bump_cool.keys():
		_bump_cool[key] = float(_bump_cool[key]) - dt
		if _bump_cool[key] <= 0.0:
			_bump_cool.erase(key)
	for h: Array in hits:
		var a: Rec = list[h[0]]
		var b: Rec = list[h[1]]
		var speed := float(h[2])
		var rammer := -1 if int(h[3]) < 0 else (list[h[3]] as Rec).id
		if speed > 1.5:
			a.hit_by = b.id
			a.hit_at = round_time
			b.hit_by = a.id
			b.hit_at = round_time
		if rammer >= 0:
			stats.rams += 1
		if speed >= BUMP_LOUD or rammer >= 0:
			var key := Vector2i(mini(a.id, b.id), maxi(a.id, b.id))
			if not _bump_cool.has(key):
				_bump_cool[key] = 0.2
				Net.broadcast([Proto.SU_BUMP, a.id, b.id, speed, rammer])
	_phases(dt)
	_snap_in -= 1
	if _snap_in <= 0:
		_snap_in = SNAP_TICKS
		_send_snapshot()
	_flow_in -= dt
	if _flow_in <= 0.0:
		_send_flow()

func _events(r: Rec) -> void:
	var ev := r.st.events
	if ev & P.EV_DASH:
		stats.dashes += 1
		Net.broadcast([Proto.SU_DASH, r.id], false)
	if ev & P.EV_BUMPER and r.st.bumper >= 0:
		Net.broadcast([Proto.SU_BOING, r.st.bumper, r.id], false)
	if ev & P.EV_FALL:
		r.falls += 1
		if phase == Phase.FIGHT:
			_eliminate(r)
		else:
			# Warm-up and between rounds: back on the ring in a moment.
			r.respawn_in = RESPAWN
			Net.broadcast([Proto.SU_OUT, r.id, -1, 0, round_time])
	if r.respawn_in > 0.0:
		r.respawn_in -= P.DT
		if r.respawn_in <= 0.0 and phase != Phase.FIGHT:
			P.place(r.st, arena.spawn(_rng.randi() % 8, 8))
			r.st.ghost = GHOST

func _eliminate(r: Rec) -> void:
	r.st.out = true
	r.out_time = round_time
	r.place = alive_count() + 1
	stats.outs += 1
	var by := -1
	if r.hit_by >= 0 and round_time - r.hit_at < KO_WINDOW and players.has(r.hit_by):
		by = r.hit_by
		(players[by] as Rec).kos += 1
		stats.kos += 1
	Net.broadcast([Proto.SU_OUT, r.id, by, r.place, round_time])
	print("[sumo-host] %s out %s at %.1f%s" % [r.name, RaceHud.ordinal(r.place), round_time, " (KO by %s)" % (players[by] as Rec).name if by >= 0 else ""])
	if alive_count() == 2 and duel_at < 0.0:
		duel_at = round_time
	_check_end()

## A snapshot row: [id, pos, vel, flags, fall, ghost, ack, dash_cd, ram, iron].
static func row(r: Rec) -> Array:
	var s := r.st
	return [r.id, s.pos, s.vel, s.sflags(), s.fall, s.ghost, r.ack, s.dash_cd, s.ram, s.iron]

## A row back into a state (clients: the host's verdict on a marble).
static func apply_row(st: SumoPhysics.SumoState, rw: Array) -> void:
	st.pos = rw[1]
	st.vel = rw[2]
	st.set_sflags(int(rw[3]))
	st.fall = float(rw[4])
	st.ghost = float(rw[5])
	st.dash_cd = float(rw[7])
	st.ram = float(rw[8])
	st.iron = float(rw[9]) if rw.size() > 9 else 0.0

func _send_snapshot() -> void:
	var rows: Array = []
	for r: Rec in fighters():
		rows.append(row(r))
	Net.broadcast([Proto.SU_SNAP, tick, round_time, rows, [pickup_kind, pickup_pos.x, pickup_pos.y]], false)

func _step_pickups(list: Array, t: float) -> void:
	if phase != Phase.FIGHT:
		pickup_kind = 0
		return
	if pickup_kind == 0:
		if round_time >= _next_pickup:
			var spot := _pickup_spot(t)
			if spot.x < 900.0:
				_pickup_seq += 1
				pickup_kind = PICKUP_DASH if _pickup_seq % 2 == 1 else PICKUP_IRON
				pickup_pos = spot
			else:
				_next_pickup = round_time + 5.0
		return
	if not arena.floor_ok(pickup_pos, t):
		pickup_kind = 0
		_next_pickup = round_time + PICKUP_EVERY * 0.75
		return
	for r: Rec in list:
		if not r.st.alive():
			continue
		if Vector2(r.st.pos.x, r.st.pos.z).distance_to(pickup_pos) <= PICKUP_RADIUS:
			if pickup_kind == PICKUP_DASH:
				r.st.dash_cd = 0.0
				r.st.ram = maxf(r.st.ram, 0.25)
			elif pickup_kind == PICKUP_IRON:
				r.st.iron = IRON_TIME
			pickup_kind = 0
			_next_pickup = round_time + PICKUP_EVERY
			return

func _pickup_spot(t: float) -> Vector2:
	# Prefer exact center; if obstructed by a hole, post, or center bumper, offset onto the inner ring.
	var blocked := arena.hole_r > 0.0 or arena.post != null
	if not blocked:
		for b in arena.bumpers:
			if b.alive and b.pos.length() < b.r + 1.1:
				blocked = true
				break
	if not blocked and arena.floor_ok(Vector2.ZERO, t):
		return Vector2.ZERO
	var rad := maxf(arena.hole_r + 1.8, 2.2)
	for i in range(8):
		var ang := float(_pickup_seq) * 1.7 + i * TAU / 8.0
		var p := Vector2(cos(ang), sin(ang)) * rad
		if arena.floor_ok(p, t):
			var clear := true
			for b in arena.bumpers:
				if b.alive and b.pos.distance_to(p) < b.r + 1.0:
					clear = false
					break
			if clear:
				return p
	return Vector2(999.0, 999.0)

func _send_flow() -> void:
	_flow_in = FLOW_INTERVAL
	Net.broadcast([Proto.SU_FLOW, phase, maxf(left, 0.0)])

# --- Phases -----------------------------------------------------------------------------

func _phases(dt: float) -> void:
	match phase:
		Phase.WARMUP:
			var humans := 0
			for r: Rec in players.values():
				if not r.bot and not r.guest:
					humans += 1
			if humans <= 1 and SumoConfig.warmup <= 0.0:
				left = minf(left, WARMUP_SOLO + 0.5)
			left -= dt
			if left <= 2.0 and players.size() > 0:
				_pregen(SumoGen.size_for(players.size()))
			if left <= 0.0:
				_start_round()
		Phase.COUNTDOWN:
			round_time += dt
			left -= dt
			if left <= 0.0:
				_fight()
		Phase.FIGHT:
			round_time += dt
			left = maxf(0.0, arena.end_time - tick * P.DT)
			if tick * P.DT > arena.end_time + OVERTIME:
				_end_round()
		Phase.ROUND_END:
			left -= dt
			_pregen(SumoGen.size_for(players.size()))
			if left <= 0.0:
				_start_round()
		Phase.MATCH_END:
			left -= dt
			_pregen(SumoGen.size_for(players.size()))
			if left <= 0.0:
				_new_match()

## Host: start now (Enter in the warm-up), or the rematch now (on the podium).
func skip() -> void:
	if phase == Phase.WARMUP or phase == Phase.MATCH_END:
		left = 0.0

func _start_round() -> void:
	if phase == Phase.ROUND_END or phase == Phase.WARMUP:
		# The next arena in the shuffled order (the warm-up's for round 1).
		if phase == Phase.ROUND_END:
			var at := order.find(arena_id)
			arena_id = order[(at + 1) % order.size()]
	var list: Array = players.values()
	_make_arena(SumoGen.size_for(list.size()), true)
	scene.call("change_arena", arena)
	list.shuffle()
	var spawn: Array = []
	for i in range(list.size()):
		var r: Rec = list[i]
		spawn.append(r.id)
		r.in_round = true
		r.place = 0
		r.out_time = -1.0
		r.respawn_in = -1.0
		r.hit_by = -1
		r.hit_at = -100.0
		r.starved = 0
		P.place(r.st, arena.spawn(i, list.size()))
		r.st.frozen = true
	started = list.size()
	round_time = 0.0
	duel_at = -1.0
	tick = 0
	pickup_kind = 0
	_next_pickup = PICKUP_FIRST
	_pickup_seq = 0
	setup = _make_setup(spawn)
	Net.broadcast([Proto.SU_SETUP, setup])
	phase = Phase.COUNTDOWN
	left = COUNTDOWN_TIME
	_send_flow()
	print("[sumo-host] round %d on %s \"%s\" seed %d (%d marbles, first to %d, built in %.0f ms, hash %s)" % [round, arena_id, arena.name, arena.arena_seed, started, need, gen_ms, arena.geometry_hash()])

func _fight() -> void:
	phase = Phase.FIGHT
	if alive_count() == 2:
		duel_at = round_time
	for r: Rec in fighters():
		r.st.frozen = false
	_send_flow()

func _check_end() -> void:
	if phase != Phase.FIGHT:
		return
	var alive := alive_count()
	if alive == 0 or (alive == 1 and started >= 2):
		_end_round()

func _end_round() -> void:
	if phase != Phase.FIGHT:
		return
	stats.rounds += 1
	stats.round_time += round_time
	var winner: Rec = null
	var standing: Array = []
	for r: Rec in fighters():
		if not r.st.out:
			standing.append(r)
	if standing.size() == 1 and started >= 2:
		winner = standing[0]
	elif standing.is_empty() and started >= 2:
		# Everyone gone: the last to fall wins, if alone in that.
		var last := -1.0
		var tied := false
		for r: Rec in fighters():
			if r.out_time > last + 0.001:
				last = r.out_time
				winner = r
				tied = false
			elif absf(r.out_time - last) <= 0.001:
				tied = true
		if tied:
			winner = null
	if winner != null:
		winner.wins += 1
		winner.place = 1
	else:
		stats.draws += 1
	var over := winner != null and winner.wins >= need
	Net.broadcast([Proto.SU_ROUND, winner.id if winner != null else -1, _standings(), over])
	print("[sumo-host] round %d over at %.1f s: %s" % [round, round_time, ("%s wins (%d/%d)" % [winner.name, winner.wins, need]) if winner != null else "draw"])
	if over:
		phase = Phase.MATCH_END
		# A party's host gets time to choose: rematch, or back to the party.
		left = MATCH_END_TIME * (2.0 if Party.active() else 1.0)
		stats.matches += 1
		Net.broadcast([Proto.SU_RESULTS, _podium()])
		print("[sumo-host] match winner: %s" % winner.name)
		_report_ladder(winner)
	else:
		phase = Phase.ROUND_END
		left = ROUND_END_TIME
		round += 1
	_send_flow()

## A quick match against bots alone moves SkillLadder, once a match: never
## with other people (LAN, couch guests) or in a party.
func _report_ladder(winner: Rec) -> void:
	if not SumoConfig.is_quick() or _had_people:
		return
	var humans := 0
	for r: Rec in players.values():
		if not r.bot:
			humans += 1
	if humans != 1 or not players.has(Net.local_id):
		return
	var level := SkillLadder.report(SumoConfig.LADDER_ID, winner.id == Net.local_id)
	ladder_level = level
	print("[sumo-host] quick play: %s, next: %s (%d %s bots)" % ["won" if winner.id == Net.local_id else "lost", SkillLadder.label(SumoConfig.LADDER_ID),
		SumoConfig.bot_count(), ["easy", "normal", "hard", "rookie"][SumoConfig.bot_skill()]])
	# The rematch plays at the new level (its skill and how many bots).
	for r: Rec in players.values():
		if r.bot:
			r.brain = SumoBot.new(SumoConfig.bot_skill(), _rng.randi())
	fill_bots()

## Round wins first, then KOs, then fewer falls.
func _standings() -> Array:
	var by: Array = players.values()
	by.sort_custom(func(a: Rec, b: Rec) -> bool:
		if a.wins != b.wins:
			return a.wins > b.wins
		if a.kos != b.kos:
			return a.kos > b.kos
		return a.id < b.id)
	var out: Array = []
	for r: Rec in by:
		out.append([r.id, r.name, r.color, r.bot, r.wins, r.kos, r.falls])
	return out

func _podium() -> Array:
	return _standings()

func _new_match() -> void:
	round = 1
	for r: Rec in players.values():
		r.wins = 0
		r.kos = 0
		r.falls = 0
	_new_order()
	arena_id = order[0]
	phase = Phase.WARMUP
	_start_round()

func standings_now() -> Array:
	return _standings()

func summary() -> String:
	var starved := 0
	for r: Rec in players.values():
		if not r.bot:
			starved += r.starved
	return "rounds %d matches %d draws %d avg_round %.1f outs %d kos %d dashes %d rams %d knocks %d inputs %d starved %d skipped %d gen_ms_max %.0f" % [
		stats.rounds, stats.matches, stats.draws, stats.round_time / maxf(1.0, stats.rounds), stats.outs, stats.kos,
		stats.dashes, stats.rams, stats.knocks, stats.inputs, starved, stats.skipped, float(stats.get("gen_ms_max", 0.0))]
