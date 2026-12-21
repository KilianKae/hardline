class_name RaceServer
extends RefCounted
## The race host's authority (lives on the host's race scene; sees only
## messages, its own player's and bots' through the Net loopback).
##
## Owners drive their own cars and report 30 Hz state; the host checks every
## report (speed budget, staying on its stretch of road, resets only back to
## the road behind), follows each car with its own Tracker and decides laps,
## places, finishes, knockouts, item rolls, rocket hits and the phases:
## WARMUP (free driving while people join) -> COUNTDOWN (grid, lights) ->
## RACING -> RESULTS -> VOTE (single races) -> COUNTDOWN on the next track.
## A Cup runs four tracks back to back and adds up the points.

enum Phase { WARMUP, COUNTDOWN, RACING, RESULTS, VOTE }

const MODES := ["race", "knockout", "trial"]
const MODE_NAMES := {"race": "Race", "knockout": "Knockout", "trial": "Time Trial"}
const POINTS := [10, 8, 6, 5, 4, 3, 2, 1]
## This session is a solo QUICK RACE against bots: their level follows
## SkillLadder (set by the menu, never in custom races, LAN or parties).
static var ladder := false

const WARMUP_TIME := 10.0
const WARMUP_SOLO := 3.0
const JOIN_EXTEND := 8.0
const COUNTDOWN_TIME := 4.0
const FINISH_GRACE := 20.0
const RESULTS_TIME := 10.0
const VOTE_TIME := 10.0
const CUP_ROUNDS := 4
const SNAP_INTERVAL := 0.05
const FLOW_INTERVAL := 1.0
## Knockout: the last car goes out every KO_INTERVAL s from KO_FIRST s.
const KO_FIRST := 30.0
const KO_INTERVAL := 15.0
const KO_WARN := 5.0
## Movement budget per report: top speed with boost, plus slack for jitter.
const SPEED_BUDGET := CarPhysics.MAX_SPEED * CarPhysics.BOOST_SPEED * 1.35
const BUDGET_SLACK := 70.0
const BOT_NAMES := ["Ziggy", "Bolt", "Mako", "Rook", "Vex", "Nova", "Pip", "Dune", "Jinx", "Echo", "Taz", "Kilo"]

class Rec:
	var id := 0
	var name := ""
	var bot := false
	var color := -1
	var color_pref := -1
	var body := 0
	var paint := 0
	var in_race := false
	var tracker: RaceTrack.Tracker
	var pos := Vector2.ZERO
	var rot := 0.0
	var vel := Vector2.ZERO
	var steer := 0.0
	var flags := 0
	var seq := -1
	var heard := 0.0
	var finished := false
	var finish_time := 0.0
	var finish_order := 0
	var out := false
	var out_order := 0
	var lap_start := 0.0
	var best_lap := 0.0
	var laps_done := 0
	var restarted := false   # Time Trial restart: the next crossing starts a lap
	var item := -1
	var item_count := 0
	var shield_until := 0.0
	var spin_until := 0.0
	var place := 0
	var points := 0
	var cup := 0
	var vote := -1
	var rejected := 0

var race: Node
var players := {}
## Couch guests (split screen): ids the host drives for its extra local
## players. They count as humans; their messages come through the loopback
## like a bot's.
var guests := {}
var phase := Phase.WARMUP
var left := WARMUP_TIME
var race_time := 0.0
var setup := {}
var track_id := "greenhill"
var mode := "race"
var laps := 3
var items_on := true
var round := 1
var rounds := 1
var cup_tracks: Array = []
var vote_options := PackedStringArray()
var _seq := 0
var _snap_in := 0.0
var _flow_in := 0.0
var _finishers := 0
var _outs := 0
var _first_finish := -1.0
var _ko_next := 0.0
var _ko_warned := false
var _rng := RandomNumberGenerator.new()
var _fid := 1
## Host-side rockets: fid -> {s, d, owner, target, age}
var _rockets := {}
## Oil slicks: fid -> {pos, owner, age}
var _oils := {}
## Box respawn timers: box -> seconds.
var _box_wait := {}
## The host's own view of which boxes stand (the drawing side predicts).
var _box_ready: Array[bool] = []
## Stats for test summaries.
var stats := {"laps": 0, "finishes": 0, "rejected": 0, "items": 0, "rocket_hits": 0, "oil_hits": 0, "races": 0, "kos": 0}

func _init(r: Node) -> void:
	race = r
	_rng.randomize()
	mode = Settings.race_mode if Settings.race_mode in MODES else "race"
	items_on = Settings.race_items and mode != "trial"
	rounds = CUP_ROUNDS if Settings.race_cup and mode == "race" else 1
	if rounds > 1:
		cup_tracks = _pick_cup(Settings.race_track)
		track_id = cup_tracks[0]
	else:
		track_id = TrackDefs.resolve(Settings.race_track)
	laps = _laps_for(track_id)
	setup = _make_setup([])
	phase = Phase.WARMUP
	left = WARMUP_TIME

static func now() -> float:
	return Net.now()

func _laps_for(id: String) -> int:
	if mode == "trial":
		return 0
	if mode == "knockout":
		return 99
	if Settings.race_laps > 0:
		return Settings.race_laps
	return TrackDefs.laps_for(id)

## Four tracks for a cup, `first` first (a built-in one); never opening on
## `avoid` (the track a finished cup just ended on).
func _pick_cup(first: String, avoid := "") -> Array:
	var ids: Array = TrackDefs.ids()
	ids.shuffle()
	if ids.size() > 1 and ids[0] == avoid:
		ids.append(ids.pop_front())
	var out: Array = []
	var f := TrackDefs.resolve(first)
	if not f.begins_with("random") and not f.begins_with("daily"):
		out.append(f)
	for id: String in ids:
		if out.size() >= CUP_ROUNDS:
			break
		if not out.has(id):
			out.append(id)
	return out

func _make_setup(grid: Array) -> Dictionary:
	return {
		"track": track_id, "laps": laps, "mode": mode, "items": items_on,
		"round": round, "rounds": rounds, "grid": PackedInt64Array(grid),
		"collisions": mode != "trial",
		"shape": TrackDefs.build(track_id).shape() if track_id.contains(":") else 0,
	}

# --- Roster --------------------------------------------------------------------------

func handle(from: int, msg: Array) -> void:
	match int(msg[0]):
		Proto.HELLO: _on_hello(from, str(msg[2]))
		Proto.R_STATE: _on_state(from, msg)
		Proto.R_GRAB: _on_grab(from, int(msg[1]))
		Proto.R_USE: _on_use(from, msg)
		Proto.R_HIT: _on_hit(from, int(msg[1]))
		Proto.R_VOTE: _on_vote(from, int(msg[1]))
		Proto.R_LOOK: _on_look(from, int(msg[1]), int(msg[2]), int(msg[3]))
		Proto.R_HORN:
			if players.has(from):
				Net.broadcast([Proto.R_HONK, from, clampi(int(msg[1]), 0, 2)])

## The host's own player, and its couch guests (returns their ids).
func add_local(id: int, pname: String, guest_names := PackedStringArray()) -> Array:
	_join(id, pname, false)
	var ids: Array = []
	for i in range(guest_names.size()):
		if players.size() >= Net.MAX_PLAYERS:
			break
		var gid := Net.free_bot_id()
		Net.add_bot(gid)
		guests[gid] = true
		_join(gid, guest_names[i], false, (Settings.car_body + i + 1) % RaceCar.BODIES.size())
		ids.append(gid)
	fill_bots()
	return ids

func _on_hello(from: int, pname: String) -> void:
	if Net.is_bot(from):
		_remove_bot(from)
	if players.has(from):
		return
	# A bot gives up its seat only when the grid is full.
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

func _join(id: int, pname: String, bot: bool, body := -1) -> void:
	var rec := Rec.new()
	rec.id = id
	rec.name = pname
	rec.bot = bot
	if id == Net.local_id:
		rec.color_pref = Settings.color_pref
		rec.body = clampi(Settings.car_body, 0, RaceCar.BODIES.size() - 1)
		rec.paint = RaceRecords.paint_to_use()
	elif bot:
		rec.body = _rng.randi() % RaceCar.BODIES.size()
		rec.paint = [0, 0, 1, 1, 2, 3, 4, 5][_rng.randi() % 8]
	if body >= 0:
		rec.body = body
	rec.heard = now()
	_assign_color(rec)
	rec.tracker = RaceTrack.Tracker.new(race.track, race.track.grid(0)[2])
	# Warm-up: everyone drives at once. Mid-race joiners watch until the next start.
	rec.in_race = phase == Phase.WARMUP
	players[id] = rec
	if not bot and not guests.has(id):
		Net.send_to(id, [Proto.WELCOME, id, Proto.PROTOCOL, _full_state(id)])
	Net.broadcast([Proto.JOINED, id, rec.name, rec.color, bot], true, id)
	Net.broadcast([Proto.R_LOOK_SET, id, rec.color, rec.body, rec.paint], true, id)
	print("[race-host] %s%s joined (%d players)" % [pname, " (bot)" if bot else "", players.size()])

func _full_state(id: int) -> Dictionary:
	var roster: Array = []
	for r: Rec in players.values():
		roster.append([r.id, r.name, r.color, r.body, r.bot, r.in_race, r.cup, r.paint])
	var boxes: Array = []
	_ensure_boxes()
	for b: bool in _box_ready:
		boxes.append(b)
	return {
		"game": "race", "setup": setup, "phase": phase, "left": left, "race_time": race_time,
		"roster": roster, "boxes": boxes, "you": id,
	}

func remove_player(id: int) -> void:
	if players.erase(id):
		Net.broadcast([Proto.LEFT, id])
		fill_bots()
		_check_race_end()

func fill_bots() -> void:
	var humans := 0
	var bots := 0
	for r: Rec in players.values():
		if r.bot:
			bots += 1
		else:
			humans += 1
	# Exactly the bots the host picked (none by default); they only give up
	# their places when the grid is full of people.
	var bot_count := 0 if mode == "trial" else clampi(Settings.race_bots, 0, Net.MAX_PLAYERS - 1)
	var want := clampi(bot_count, 0, maxi(0, Net.MAX_PLAYERS - humans))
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
			Net.broadcast([Proto.R_LOOK_SET, holder.id, holder.color, holder.body, holder.paint])
			return
	if rec.color >= 0 and not used.has(rec.color):
		return
	for i in range(n):
		if not used.has(i):
			rec.color = i
			return
	rec.color = players.size() % n

func _on_look(from: int, color: int, body: int, paint: int) -> void:
	var rec: Rec = players.get(from)
	if rec == null:
		return
	rec.color_pref = clampi(color, -1, Player.COLORS.size() - 1)
	rec.body = clampi(body, 0, RaceCar.BODIES.size() - 1)
	rec.paint = clampi(paint, 0, RaceCar.PAINTS.size() - 1)
	if rec.color_pref >= 0 and rec.color != rec.color_pref:
		rec.color = -1
	_assign_color(rec)
	Net.broadcast([Proto.R_LOOK_SET, from, rec.color, rec.body, rec.paint])

# --- Car state ---------------------------------------------------------------------

func _on_state(from: int, msg: Array) -> void:
	var rec: Rec = players.get(from)
	if rec == null or not rec.in_race:
		return
	var seq := int(msg[1])
	if seq <= rec.seq:
		return
	var t := now()
	var dt := clampf(t - rec.heard, 0.0, 1.0)
	var pos: Vector2 = msg[2]
	var flags := int(msg[6])
	var track: RaceTrack = race.track
	var moved := pos.distance_to(rec.pos)
	var budget := SPEED_BUDGET * maxf(dt, 1.0 / 30.0) + BUDGET_SLACK
	var ok := true
	if phase == Phase.RACING and rec.seq >= 0 and not rec.finished and not rec.out:
		if flags & RaceCar.F_RESET != 0:
			# Back on the road, at or behind where it was; in Time Trial also
			# back to the start (RESTART LAP).
			var i := track.nearest(pos, rec.tracker.idx)
			var p := track.project(pos, i)
			var back := track.ds(p.x, rec.tracker.s)
			var g: Array = track.grid(0)
			var restart := mode == "trial" and pos.distance_to(g[0]) < 60.0 and moved > 200.0
			ok = restart or (absf(p.y) < track.hw and back >= -80.0 and back < 900.0)
			if restart:
				rec.tracker.reset_to(float(g[2]), 0.0)
				rec.tracker.crossings = rec.laps_done
				rec.restarted = true
			elif ok:
				rec.tracker.idx = i
				rec.tracker.s = p.x
				rec.tracker.d = p.y
		elif moved > budget:
			ok = false
	if not ok:
		rec.rejected += 1
		stats.rejected += 1
		rec.seq = seq
		rec.heard = t
		return
	rec.seq = seq
	rec.heard = t
	rec.pos = pos
	rec.rot = float(msg[3])
	rec.vel = msg[4]
	rec.steer = float(msg[5])
	rec.flags = (flags & ~(RaceCar.F_FINISHED | RaceCar.F_OUT | RaceCar.F_RESET | RaceCar.F_SHIELD))
	if t < rec.shield_until:
		rec.flags |= RaceCar.F_SHIELD
	if rec.finished:
		rec.flags |= RaceCar.F_FINISHED
	if rec.out:
		rec.flags |= RaceCar.F_OUT
	var before := rec.tracker.crossings
	rec.tracker.update(pos)
	if phase != Phase.RACING:
		rec.tracker.crossings = 0 if phase == Phase.COUNTDOWN else rec.tracker.crossings
		return
	if rec.tracker.crossings > before and not rec.finished and not rec.out:
		_crossed(rec)

func _crossed(rec: Rec) -> void:
	if rec.restarted:
		# A restarted Time Trial lap starts here, clean.
		rec.restarted = false
		rec.lap_start = race_time
		rec.tracker.crossings = rec.laps_done + 1
		return
	var c := rec.tracker.crossings
	if c < 2:
		return  # the first crossing starts lap 1 (the clock started at GO)
	if c - 1 > rec.laps_done + 1:
		# Never more than one lap at a time.
		rec.tracker.crossings = rec.laps_done + 2
		c = rec.tracker.crossings
	if c - 1 <= rec.laps_done:
		return  # crossed back and forth over the line
	var lap_time := race_time - rec.lap_start
	rec.lap_start = race_time
	rec.laps_done = c - 1
	if rec.best_lap <= 0.0 or lap_time < rec.best_lap:
		rec.best_lap = lap_time
	stats.laps += 1
	Net.broadcast([Proto.R_LAP, rec.id, c, lap_time, rec.best_lap])
	if laps > 0 and rec.laps_done >= laps:
		_finish(rec)
	elif mode == "knockout" and _cars_in_race() == 1 and rec.laps_done >= race.track.laps:
		_finish(rec)   # nobody to knock out: a race of the track's laps

func _finish(rec: Rec) -> void:
	rec.finished = true
	_finishers += 1
	rec.finish_order = _finishers
	rec.finish_time = race_time
	rec.flags |= RaceCar.F_FINISHED
	stats.finishes += 1
	if _first_finish < 0.0:
		_first_finish = race_time
	Net.broadcast([Proto.R_FINISH, rec.id, _finishers, race_time, rec.best_lap])
	print("[race-host] %s finished %d at %.2f (best lap %.2f)" % [rec.name, _finishers, race_time, rec.best_lap])
	_check_race_end()

# --- Items -----------------------------------------------------------------------------

func _on_grab(from: int, box: int) -> void:
	var rec: Rec = players.get(from)
	var boxes: Array = race.track.boxes
	if rec == null or not items_on or phase != Phase.RACING or box < 0 or box >= boxes.size():
		return
	_ensure_boxes()
	if not _box_ready[box] or _box_wait.has(box):
		return
	if (boxes[box].pos as Vector2).distance_to(rec.pos) > 160.0:
		return
	_box_wait[box] = RaceItems.BOX_RESPAWN
	_box_ready[box] = false
	Net.broadcast([Proto.R_BOX, box, false, from])
	if rec.item >= 0 or rec.finished:
		return
	var running := 0
	for r: Rec in players.values():
		if r.in_race and not r.finished and not r.out:
			running += 1
	rec.item = RaceItems.roll(rec.place, maxi(running, 1), _rng)
	rec.item_count = 3 if rec.item == RaceItems.TRIPLE else 1
	stats.items += 1
	Net.send_to(from, [Proto.R_ITEM, rec.item])

func _on_use(from: int, msg: Array) -> void:
	var rec: Rec = players.get(from)
	if rec == null or rec.item < 0 or phase != Phase.RACING:
		return
	var kind := int(msg[1])
	if kind != rec.item:
		Net.send_to(from, [Proto.R_ITEM, rec.item])
		return
	var pos: Vector2 = msg[2]
	if pos.distance_to(rec.pos) > 200.0:
		pos = rec.pos
	var rot := float(msg[3])
	rec.item_count -= 1
	if rec.item_count <= 0:
		rec.item = -1
	match kind:
		RaceItems.NITRO, RaceItems.TRIPLE:
			Net.broadcast([Proto.R_FX, RaceItems.FX_NITRO, 0, from, pos, rot, -1])
		RaceItems.SHIELD:
			rec.shield_until = now() + RaceItems.SHIELD_TIME
			Net.broadcast([Proto.R_FX, RaceItems.FX_SHIELD, 0, from, pos, rot, -1])
		RaceItems.OIL:
			var back := pos - Vector2.from_angle(rot) * 46.0
			var fid := _fid
			_fid += 1
			_oils[fid] = {"pos": back, "owner": from, "age": 0.0}
			Net.broadcast([Proto.R_FX, RaceItems.FX_OIL, fid, from, back, rot, -1])
		RaceItems.ROCKET:
			var fid := _fid
			_fid += 1
			var start_s := rec.tracker.s + 40.0
			var target := _car_ahead(rec)
			_rockets[fid] = {"s": start_s, "d": rec.tracker.d, "owner": from, "target": target, "age": 0.0}
			Net.broadcast([Proto.R_FX, RaceItems.FX_ROCKET, fid, from, Vector2(start_s, rec.tracker.d), rot, target])
	if rec.item < 0:
		Net.send_to(from, [Proto.R_ITEM, -1])

func _car_ahead(rec: Rec) -> int:
	var best := -1
	var best_gap := INF
	var my := rec.tracker.distance()
	for r: Rec in players.values():
		if r == rec or not r.in_race or r.finished or r.out:
			continue
		var gap := r.tracker.distance() - my
		if gap > 0.0 and gap < best_gap:
			best_gap = gap
			best = r.id
	return best

func _on_hit(from: int, fid: int) -> void:
	var rec: Rec = players.get(from)
	if rec == null or not _oils.has(fid):
		return
	var o: Dictionary = _oils[fid]
	if (o.pos as Vector2).distance_to(rec.pos) > 220.0:
		return
	_oils.erase(fid)
	Net.broadcast([Proto.R_GONE, fid, o.pos])
	if now() < rec.shield_until:
		rec.shield_until = 0.0
		Net.broadcast([Proto.R_SPIN, from, int(o.owner), RaceItems.SPIN_BLOCKED])
	elif now() >= rec.spin_until:
		rec.spin_until = now() + 0.9 + CarPhysics.SPIN_INVULN
		stats.oil_hits += 1
		Net.broadcast([Proto.R_SPIN, from, int(o.owner), RaceItems.SPIN_OIL])

func _ensure_boxes() -> void:
	var n: int = race.track.boxes.size()
	if _box_ready.size() != n:
		_box_ready.clear()
		for i in range(n):
			_box_ready.append(true)

func _tick_items(dt: float) -> void:
	for b: int in _box_wait.keys():
		_box_wait[b] = float(_box_wait[b]) - dt
		if _box_wait[b] <= 0.0:
			_box_wait.erase(b)
			_box_ready[b] = true
			Net.broadcast([Proto.R_BOX, b, true, -1])
	for fid: int in _oils.keys():
		_oils[fid].age = float(_oils[fid].age) + dt
		if _oils[fid].age > RaceItems.OIL_LIFE:
			_oils.erase(fid)
	var track: RaceTrack = race.track
	for fid: int in _rockets.keys():
		var rk: Dictionary = _rockets[fid]
		rk.age = float(rk.age) + dt
		var tgt: Rec = players.get(int(rk.target))
		var td: float = tgt.tracker.d if tgt != null and track.ds(float(rk.s), tgt.tracker.s) < 900.0 else float(rk.d)
		var p := RaceItems.rocket_step(rk, track, dt, td)
		var hit: Rec = null
		for r: Rec in players.values():
			if r.id == int(rk.owner) or not r.in_race or r.out or r.flags & RaceCar.F_AIR != 0 or now() < r.spin_until:
				continue
			if r.pos.distance_to(p) < RaceItems.ROCKET_HIT:
				hit = r
				break
		if hit != null or rk.age > RaceItems.ROCKET_LIFE:
			_rockets.erase(fid)
			Net.broadcast([Proto.R_GONE, fid, p])
			if hit != null:
				if now() < hit.shield_until:
					hit.shield_until = 0.0
					Net.broadcast([Proto.R_SPIN, hit.id, int(rk.owner), RaceItems.SPIN_BLOCKED])
				else:
					hit.spin_until = now() + 1.25 + CarPhysics.SPIN_INVULN
					stats.rocket_hits += 1
					Net.broadcast([Proto.R_SPIN, hit.id, int(rk.owner), RaceItems.SPIN_ROCKET])

# --- Places ---------------------------------------------------------------------------

func _rank() -> void:
	var list: Array = []
	for r: Rec in players.values():
		if r.in_race:
			list.append(r)
	list.sort_custom(func(a: Rec, b: Rec) -> bool:
		if a.out != b.out:
			return not a.out
		if a.out:
			return a.out_order > b.out_order
		if mode == "trial":
			var ab := a.best_lap if a.best_lap > 0.0 else 9999.0
			var bb := b.best_lap if b.best_lap > 0.0 else 9999.0
			if ab != bb:
				return ab < bb
			return a.tracker.distance() > b.tracker.distance()
		if a.finished != b.finished:
			return a.finished
		if a.finished:
			return a.finish_order < b.finish_order
		return a.tracker.distance() > b.tracker.distance())
	for i in range(list.size()):
		(list[i] as Rec).place = i + 1

func _send_snapshot() -> void:
	_seq += 1
	var rows: Array = []
	for r: Rec in players.values():
		if not r.in_race or r.seq < 0:
			continue
		rows.append([r.id, r.pos, r.rot, r.vel, r.steer, r.flags, r.place, clampi(r.tracker.crossings, 1, 99), r.tracker.distance()])
	Net.broadcast([Proto.R_SNAP, _seq, now(), rows, race_time], false)

# --- Phases ------------------------------------------------------------------------------

func tick(dt: float) -> void:
	_rank()
	_snap_in -= dt
	if _snap_in <= 0.0:
		_snap_in = SNAP_INTERVAL
		_send_snapshot()
	_flow_in -= dt
	if _flow_in <= 0.0:
		_send_flow()
	match phase:
		Phase.WARMUP:
			var humans := 0
			for r: Rec in players.values():
				if not r.bot:
					humans += 1
			if humans <= 1:
				# Alone: a short warm-up (a quick race is about racing). A
				# friend who joins stretches it again (JOIN_EXTEND).
				left = minf(left, WARMUP_SOLO + 0.5) if Settings.automated() or mode == "trial" or ladder else left
			left -= dt
			if left <= 0.0:
				_start_countdown()
		Phase.COUNTDOWN:
			left -= dt
			if left <= 0.0:
				_go()
		Phase.RACING:
			race_time += dt
			if items_on:
				_tick_items(dt)
			if mode == "knockout":
				_tick_knockout()
			if mode == "trial":
				left -= dt
				if left <= 0.0:
					_end_race()
			elif _first_finish >= 0.0:
				left = _first_finish + FINISH_GRACE - race_time
				if left <= 0.0:
					_end_race()
			_check_race_end()
		Phase.RESULTS:
			left -= dt
			if left <= 0.0:
				if rounds > 1:
					_next_cup_round()
				else:
					_start_vote()
		Phase.VOTE:
			left -= dt
			var voters := 0
			var voted := 0
			for r: Rec in players.values():
				if not r.bot:
					voters += 1
					if r.vote >= 0:
						voted += 1
			if voters > 0 and voted >= voters and left > 1.5 and VOTE_TIME - left > 3.0:
				left = 1.5
			if left <= 0.0:
				_end_vote()

func _send_flow() -> void:
	_flow_in = FLOW_INTERVAL
	Net.broadcast([Proto.R_FLOW, phase, maxf(left, 0.0)])

## Host: start the race now (warm-up skip from the host's keyboard/pad).
func skip_warmup() -> void:
	if phase == Phase.WARMUP:
		left = 0.0

func _start_countdown() -> void:
	# Grid: reverse of the last results (the winner starts at the back),
	# then players that were not in that race.
	var order: Array = []
	for r: Rec in players.values():
		order.append(r)
	order.sort_custom(func(a: Rec, b: Rec) -> bool:
		var pa := a.place if a.in_race and a.place > 0 else 0
		var pb := b.place if b.in_race and b.place > 0 else 0
		if pa != pb:
			return pa > pb
		return a.id < b.id)
	var grid: Array = []
	for r: Rec in order:
		grid.append(r.id)
	for r: Rec in players.values():
		r.in_race = true
		r.finished = false
		r.out = false
		r.finish_time = 0.0
		r.finish_order = 0
		r.out_order = 0
		r.best_lap = 0.0
		r.laps_done = 0
		r.lap_start = 0.0
		r.item = -1
		r.item_count = 0
		r.shield_until = 0.0
		r.spin_until = 0.0
		r.place = 0
		r.points = 0
		r.vote = -1
		r.flags = 0
		r.seq = -1
		var slot := grid.find(r.id)
		var g: Array = race.track.grid(slot)
		r.pos = g[0]
		r.rot = g[1]
		r.tracker.reset_to(float(g[2]), 0.0)
		r.tracker.crossings = 0
	_finishers = 0
	_outs = 0
	_first_finish = -1.0
	race_time = 0.0
	_rockets.clear()
	_oils.clear()
	_box_wait.clear()
	_box_ready.clear()
	_ensure_boxes()
	setup = _make_setup(grid)
	Net.broadcast([Proto.R_SETUP, setup])
	phase = Phase.COUNTDOWN
	left = COUNTDOWN_TIME
	_send_flow()
	print("[race-host] countdown on %s (%s, %d laps, %d cars, round %d/%d)" % [track_id, mode, laps, grid.size(), round, rounds])

func _go() -> void:
	phase = Phase.RACING
	race_time = 0.0
	left = Settings.race_trial_minutes * 60.0 if mode == "trial" else 0.0
	_ko_next = KO_FIRST
	_ko_warned = false
	stats.races += 1
	for r: Rec in players.values():
		r.lap_start = 0.0
	_send_flow()

func _tick_knockout() -> void:
	var running: Array = []
	for r: Rec in players.values():
		if r.in_race and not r.out:
			running.append(r)
	if running.size() <= 1:
		return
	if not _ko_warned and race_time >= _ko_next - KO_WARN:
		_ko_warned = true
		Net.broadcast([Proto.R_OUT, -1, int(ceil(_ko_next - race_time))])
	if race_time >= _ko_next:
		_ko_next += KO_INTERVAL
		_ko_warned = false
		var last: Rec = null
		for r: Rec in running:
			if last == null or r.place > last.place:
				last = r
		_outs += 1
		last.out = true
		last.out_order = _outs
		last.flags |= RaceCar.F_OUT
		stats.kos += 1
		Net.broadcast([Proto.R_OUT, last.id, last.place])
		print("[race-host] knockout: %s out in %d" % [last.name, last.place])

func _check_race_end() -> void:
	if phase != Phase.RACING:
		return
	var running := 0
	var humans_running := 0
	var total := 0
	for r: Rec in players.values():
		if not r.in_race:
			continue
		total += 1
		if not r.finished and not r.out:
			running += 1
			if not r.bot:
				humans_running += 1
	if total == 0:
		return
	if mode == "knockout":
		# Alone, there is nobody to knock out: it ends at the finish.
		if running <= (1 if total > 1 else 0):
			_end_race()
	elif mode == "race":
		# Everyone home, or every human home and the bots well behind.
		if running == 0:
			_end_race()
		elif humans_running == 0 and _first_finish >= 0.0 and race_time - _first_finish > 8.0:
			_end_race()

func _cars_in_race() -> int:
	var n := 0
	for r: Rec in players.values():
		if r.in_race:
			n += 1
	return n

func _end_race() -> void:
	if phase != Phase.RACING:
		return
	_rank()
	var list: Array = []
	for r: Rec in players.values():
		if r.in_race:
			list.append(r)
	list.sort_custom(func(a: Rec, b: Rec) -> bool: return a.place < b.place)
	var rows: Array = []
	for r: Rec in list:
		r.points = POINTS[r.place - 1] if r.place - 1 < POINTS.size() else 0
		if mode == "trial" and r.best_lap <= 0.0:
			r.points = 0
		r.cup += r.points
		var dnf := mode == "race" and not r.finished
		var time := r.finish_time if r.finished else 0.0
		rows.append([r.id, r.name, r.color, r.body, r.bot, r.place, time, r.best_lap, r.points, r.cup, dnf, r.laps_done])
	var standings: Array = []
	var by_cup: Array = players.values()
	by_cup.sort_custom(func(a: Rec, b: Rec) -> bool:
		if a.cup != b.cup:
			return a.cup > b.cup
		return a.place < b.place)
	for r: Rec in by_cup:
		standings.append([r.id, r.name, r.color, r.cup, r.bot])
	Net.broadcast([Proto.R_RESULTS, rows, standings])
	phase = Phase.RESULTS
	left = RESULTS_TIME + (4.0 if rounds > 1 and round >= rounds else 0.0)
	_send_flow()
	var line := []
	for row: Array in rows:
		line.append("%d.%s%s %.2f best %.2f" % [row[5], row[1], "(bot)" if row[4] else "", row[6], row[7]])
	print("[race-host] results %s: %s" % [track_id, ", ".join(line)])

func _next_cup_round() -> void:
	if round >= rounds:
		# A new cup: fresh tracks, points from zero.
		round = 1
		for r: Rec in players.values():
			r.cup = 0
		cup_tracks = _pick_cup(TrackDefs.RANDOM, track_id)
	else:
		round += 1
	_change_track(str(cup_tracks[(round - 1) % cup_tracks.size()]))
	_start_countdown()

func _start_vote() -> void:
	var ids: Array = TrackDefs.ids()
	ids.erase(track_id)
	ids.shuffle()
	# Two hand-made circuits and two fresh generated ones (shown by shape).
	var a := _rng.randi_range(1, 99999)
	var b := (a + _rng.randi_range(1, 99998)) % 100000
	vote_options = PackedStringArray([ids[0], ids[1], "random:%d" % a, "random:%d" % maxi(1, b)])
	for r: Rec in players.values():
		r.vote = -1
		if r.bot:
			r.vote = _rng.randi() % vote_options.size()
	phase = Phase.VOTE
	left = VOTE_TIME
	_send_votes()
	_send_flow()

func _on_vote(from: int, option: int) -> void:
	var rec: Rec = players.get(from)
	if rec == null or phase != Phase.VOTE or option < 0 or option >= vote_options.size():
		return
	rec.vote = option
	_send_votes()

func _send_votes() -> void:
	var flat := PackedInt64Array()
	for r: Rec in players.values():
		if r.vote >= 0:
			flat.append(r.id)
			flat.append(r.vote)
	Net.broadcast([Proto.R_VOTES, vote_options, flat])

func _end_vote() -> void:
	var tally := {}
	for r: Rec in players.values():
		if r.vote >= 0:
			tally[r.vote] = int(tally.get(r.vote, 0)) + 1
	var best := 0
	var ties: Array = []
	for k: int in tally:
		if int(tally[k]) > best:
			best = int(tally[k])
			ties = [k]
		elif int(tally[k]) == best:
			ties.append(k)
	var pick := TrackDefs.RANDOM if ties.is_empty() else vote_options[ties[_rng.randi() % ties.size()]]
	print("[race-host] vote: %s" % pick)
	_change_track(TrackDefs.resolve(pick))
	_start_countdown()

func _change_track(id: String) -> void:
	track_id = id
	laps = _laps_for(id)
	race.call("change_track", id)
	for r: Rec in players.values():
		r.tracker = RaceTrack.Tracker.new(race.track, race.track.grid(0)[2])

## Summary for --quit-after runs.
func summary() -> String:
	var rej := 0
	for r: Rec in players.values():
		rej += r.rejected
	return "races %d laps %d finishes %d items %d rocket_hits %d oil_hits %d kos %d rejected %d" % [
		stats.races, stats.laps, stats.finishes, stats.items, stats.rocket_hits, stats.oil_hits, stats.kos, rej]
