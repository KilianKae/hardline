class_name SwerveServer
extends RefCounted
## The Swerveline host's authority (lives on the host's scene). It owns the
## roster, the round's SwerveSim and the score. Players only send their
## steering (SW_INPUT: numbered turn values, each packet repeating the last
## few, like Edgeline's pushes); the host's own player and couch guests are
## read from this machine's keys by the scene (`set_local_turn`); bots think
## here. The host steps the sim at 60 Hz and sends:
##   SW_SNAP   30 Hz, unreliable: every head (position, heading, speed, turn,
##             width, flags, effects, the last input of yours it used)
##   SW_TRAIL  30 Hz, reliable: only the trail points laid since the last one
##             (per stroke: where it carries on, the new points and their ticks)
##   SW_EVENT  crashes, orbs, wipes, near misses, squeezes, the duel
## and SW_SETUP (arena, who is in which slot), SW_ROSTER, SW_FLOW, SW_ROUND
## and SW_RESULTS as they change.
##
## Phases: WARMUP (people join) -> COUNTDOWN (heads shown at their starts)
## -> PLAY (last head going) -> ROUND_END (the replay) -> COUNTDOWN ... A
## player who reaches the target with a 2-point lead takes the match:
## MATCH_END (the podium), then a new match. Whoever joins mid-round watches
## until the next one.

enum Phase { WARMUP, COUNTDOWN, PLAY, ROUND_END, MATCH_END }

const DT := SwerveSim.DT
const WARMUP_TIME := 7.0
const WARMUP_SOLO := 0.4
const JOIN_EXTEND := 5.0
const COUNTDOWN_TIME := 2.2
const ROUND_END_TIME := 3.4
const MATCH_END_TIME := 12.0
## A round still going this long is ended (nobody scores the rest).
const ROUND_MAX := 120.0
const SNAP_TICKS := 2
const TRAIL_TICKS := 2
const FLOW_INTERVAL := 1.0
const INPUT_BACKLOG := 6
const INPUT_KEEP := 3
const LEAD := 2
const BOT_NAMES := ["Volt", "Neon", "Flux", "Ion", "Pixel", "Lumen", "Comet", "Zap", "Echo", "Glint", "Quasar", "Strobe", "Nova", "Rift"]

class Rec:
	var id := 0
	var name := ""
	var bot := false
	var guest := false
	var color := -1
	var color_pref := -1
	var in_round := false
	var slot := -1
	var brain: SwerveBot
	var inputs := {}
	var ack := -1
	var last_turn := 0.0
	var starved := 0
	var score := 0
	var round_pts := 0
	var wins := 0
	var crashes := 0
	var place := 0
	## Rivals this player cut off this match.
	var cuts := 0

var scene: Node
var sim := SwerveSim.new()
var arena: SwerveArena
var players := {}
var phase := Phase.WARMUP
var left := WARMUP_TIME
var round := 0
var match_no := 1
var target := 30
var slot_ids := PackedInt64Array()
var local_turns := {}
var last_winner := -1
var _snap_in := 0
var _trail_in := 0
var _flow_in := 0.0
var _rng := RandomNumberGenerator.new()
var _next_seed := 0
var _had_people := false
var _theme := -1
## The ladder's level after a quick match (-1: none reported).
var ladder_level := -1
var _task := -1
var _pre: SwerveArena
var _pre_n := 0
var _pre_seed := 0
var stats := {"rounds": 0, "matches": 0, "crashes": 0, "inputs": 0, "starved": 0, "skipped": 0, "orbs": 0, "wipes": 0,
	"round_time": 0.0, "first_crash": 0.0, "duels": 0, "squeezes": 0, "nears": 0, "trail_pts": 0, "gen_ms_max": 0.0, "rejected": 0, "cuts": 0, "spirits": 0, "bursts": 0}

func _init(s: Node) -> void:
	scene = s
	_rng.randomize()
	SwerveConfig.ensure()
	_next_seed = SwerveConfig.first_seed if SwerveConfig.first_seed >= 0 else _rng.randi() % 1000000
	# The first look differs between launches: a random theme to start from.
	_theme = (_next_seed / 7) % SwerveArena.THEMES.size() if SwerveConfig.first_seed >= 0 else _rng.randi() % SwerveArena.THEMES.size()
	arena = SwerveArena.generate(_next_seed, 4, _theme)
	left = SwerveConfig.warmup if SwerveConfig.warmup > 0.0 else WARMUP_TIME

static func now() -> float:
	return Net.now()

# --- Roster ------------------------------------------------------------------------------

func handle(from: int, msg: Array) -> void:
	match int(msg[0]):
		Proto.HELLO: _on_hello(from, str(msg[2]))
		Proto.SW_INPUT: _on_input(from, int(msg[1]), msg[2])
		Proto.SW_LOOK: _on_look(from, int(msg[1]))

## The host's own player and its couch guests (returns the guests' ids).
func add_local(id: int, pname: String, guest_names := PackedStringArray()) -> Array:
	_join(id, pname, false)
	var ids: Array = []
	for i in range(guest_names.size()):
		var gid := Net.free_bot_id()
		Net.add_bot(gid)
		_join(gid, guest_names[i], false, true)
		ids.append(gid)
	fill_bots()
	_send_roster()
	return ids

func humans() -> int:
	var n := 0
	for r: Rec in players.values():
		if not r.bot:
			n += 1
	return n

## Seconds since the last person in the round went out (-1: someone's
## still steering, or it isn't the round). Past a beat the host runs the
## rest of the round at double speed: nobody waits long on bots.
var bots_only_for := -1.0
const FF_AFTER := 0.8

func people_steering() -> bool:
	if phase != Phase.PLAY or sim == null:
		return true
	for r: Rec in players.values():
		if r.bot or not r.in_round:
			continue
		var h := sim.head(r.slot)
		# A person's spirit is still playing: no fast-forward under them.
		if h != null and (h.alive or h.spirit or (not h.gone and h.crash_tick >= 0 and sim.spirits_on)):
			return true
	return false

## Extra ticks this frame (0, or 1 while only bots are left).
func fast_forward() -> int:
	if people_steering() or humans() == 0:
		bots_only_for = -1.0
		return 0
	bots_only_for = maxf(0.0, bots_only_for) + DT
	if bots_only_for <= FF_AFTER:
		return 0
	# A big field left: triple speed; a few: double.
	return 2 if sim.alive_count() >= 4 else 1

## People on other machines.
func _remote_humans() -> int:
	var n := 0
	for r: Rec in players.values():
		if not r.bot and not r.guest and r.id != Net.local_id:
			n += 1
	return n

## The target this roster would play to.
func planned_target() -> int:
	return SwerveConfig.target_for(players.size())

func _on_hello(from: int, pname: String) -> void:
	if players.has(from):
		return
	if humans() >= Net.MAX_PLAYERS:
		Net.refuse(from, "Every seat is taken")
		return
	Net.accept(from)
	_join(from, Settings.clean_name(pname), false)
	# A full game: a bot gives up its seat (its head stops where it is).
	while players.size() > Net.MAX_PLAYERS and _last_bot() >= 0:
		_stop_head(players[_last_bot()])
		_remove(_last_bot())
	if phase == Phase.WARMUP:
		left = maxf(left, JOIN_EXTEND)
	fill_bots()
	_send_roster()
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
	if bot:
		rec.brain = SwerveBot.new(SwerveConfig.bot_skill(), _rng.randi())
	players[id] = rec
	_assign_color(rec)
	if not bot and not guest and id != Net.local_id:
		Net.send_to(id, [Proto.WELCOME, id, Proto.PROTOCOL, _full_state(id)])
	print("[swerve-host] %s%s joined (%d players)" % [pname, " (bot)" if bot else "", players.size()])
	return rec

func _full_state(id: int) -> Dictionary:
	return {"game": "swerve", "setup": setup(), "phase": phase, "left": left, "roster": roster_rows(), "you": id,
		"tick": sim.tick}

func remove_player(id: int) -> void:
	var rec: Rec = players.get(id)
	if rec == null:
		return
	_remove(id)
	_stop_head(rec)
	fill_bots()
	_send_roster()
	_check_end()

## A leaver's head stops where it is (nobody scores for it).
func _stop_head(rec: Rec) -> void:
	if not rec.in_round or phase not in [Phase.COUNTDOWN, Phase.PLAY]:
		return
	var h := sim.head(rec.slot)
	if h != null:
		# Gone: no spirit for a head nobody steers.
		h.gone = true
		h.spirit = false
		h.burst_left = 0.0
	if h != null and h.alive:
		h.alive = false
		h.place = sim.alive_count() + 1
		Net.broadcast([Proto.SW_EVENT, SwerveSim.Ev.CRASH, rec.slot, -4, h.pos, sim.tick])

func _remove(id: int) -> bool:
	var rec: Rec = players.get(id)
	if rec == null:
		return false
	players.erase(id)
	if rec.bot or rec.guest:
		Net.remove_bot(id)
	Net.broadcast([Proto.LEFT, id])
	return true

func _last_bot() -> int:
	var found := -1
	for r: Rec in players.values():
		if r.bot:
			found = r.id
	return found

## Exactly the configured bots (never more than the seats, and one when you
## are alone with none, so a round can be played).
func fill_bots() -> void:
	var h := humans()
	var want := clampi(SwerveConfig.bot_count(), 0, maxi(0, Net.MAX_PLAYERS - h))
	if h == 1:
		want = maxi(want, 1)
	var bots: Array = []
	for r: Rec in players.values():
		if r.bot:
			bots.append(r)
	while bots.size() > want:
		var b: Rec = bots.pop_back()
		_remove(b.id)
	while bots.size() < want:
		var id := Net.free_bot_id()
		Net.add_bot(id)
		bots.append(_join(id, _bot_name(), true))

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
	_send_roster()

func roster_rows() -> Array:
	var out: Array = []
	for r: Rec in players.values():
		out.append([r.id, r.name, r.color, r.bot, r.score, r.wins, r.in_round, r.guest])
	return out

func _send_roster() -> void:
	Net.broadcast([Proto.SW_ROSTER, roster_rows()])

func setup() -> Dictionary:
	return {"round": round, "match": match_no, "target": target, "arena": arena.describe(), "hash": arena.geometry_hash(),
		"slots": slot_ids, "last_winner": last_winner}

func _send_flow() -> void:
	_flow_in = FLOW_INTERVAL
	Net.broadcast([Proto.SW_FLOW, phase, maxf(left, 0.0)])

# --- Inputs (Edgeline's scheme) ---------------------------------------------------------

func _on_input(from: int, seq: int, data: PackedFloat32Array) -> void:
	var rec: Rec = players.get(from)
	if rec == null or rec.bot or rec.guest or data.is_empty() or data.size() > 8:
		stats.rejected += 1
		return
	# Between rounds and while watching nothing steers: nothing to keep.
	if phase != Phase.PLAY or not rec.in_round:
		return
	var n := data.size()
	for k in range(n):
		var s := seq - (n - 1 - k)
		if s <= rec.ack or rec.inputs.has(s):
			continue
		var v := data[k]
		if not is_finite(v):
			continue
		rec.inputs[s] = clampf(v, -1.0, 1.0)
	if rec.inputs.size() > 64:
		_trim(rec, INPUT_KEEP)

## The next input in order; none queued keeps the last turn (ack stays).
func _next_input(rec: Rec) -> float:
	if rec.inputs.is_empty():
		rec.starved += 1
		stats.starved += 1
		return rec.last_turn
	if rec.ack < 0 or rec.inputs.size() > INPUT_BACKLOG:
		_trim(rec, INPUT_KEEP if rec.ack >= 0 else 1)
	var want := rec.ack + 1
	if not rec.inputs.has(want):
		var lowest := -1
		for s: int in rec.inputs:
			if lowest < 0 or s < lowest:
				lowest = s
		want = lowest
	var v := float(rec.inputs[want])
	rec.inputs.erase(want)
	rec.ack = want
	rec.last_turn = v
	stats.inputs += 1
	return v

func _trim(rec: Rec, keep: int) -> void:
	var keys: Array = rec.inputs.keys()
	keys.sort()
	var drop := keys.size() - keep
	for i in range(maxi(0, drop)):
		rec.inputs.erase(keys[i])
		stats.skipped += 1
	if not keys.is_empty() and drop > 0:
		rec.ack = maxi(rec.ack, int(keys[drop - 1]))

## The scene: this machine's player (or a couch guest) steers.
func set_local_turn(id: int, v: float) -> void:
	local_turns[id] = clampf(v, -1.0, 1.0)

# --- Tick ------------------------------------------------------------------------------------

func tick_once() -> void:
	match phase:
		Phase.WARMUP:
			# Nobody to wait for (alone, or a full couch): start now.
			if _remote_humans() == 0 and SwerveConfig.warmup <= 0.0:
				left = minf(left, WARMUP_SOLO)
			left -= DT
			if left <= 0.0:
				_new_match()
		Phase.COUNTDOWN:
			left -= DT
			_drain_inputs()
			if left <= 0.0:
				phase = Phase.PLAY
				left = 0.0
				_send_flow()
		Phase.PLAY:
			_play_tick()
		Phase.ROUND_END:
			left -= DT
			_pregen()
			if left <= 0.0:
				_start_round()
		Phase.MATCH_END:
			left -= DT
			_pregen()
			if left <= 0.0:
				_new_match()
	_snap_in -= 1
	if _snap_in <= 0:
		_snap_in = SNAP_TICKS
		_send_snapshot()
	_flow_in -= DT
	if _flow_in <= 0.0:
		_send_flow()

## Countdown: inputs keep arriving; use them up so the round starts fresh.
func _drain_inputs() -> void:
	for r: Rec in players.values():
		if not r.bot and not r.guest and r.id != Net.local_id:
			while r.inputs.size() > INPUT_KEEP:
				_next_input(r)

func _play_tick() -> void:
	var turns := {}
	for r: Rec in players.values():
		if not r.in_round or r.slot < 0:
			continue
		var h := sim.head(r.slot)
		if h == null or not (h.alive or h.spirit):
			if not r.bot and not r.guest and r.id != Net.local_id:
				_next_input(r)
			continue
		if r.bot and not h.alive:
			turns[r.slot] = r.brain.spirit_think(sim, h, DT)
		elif r.bot:
			turns[r.slot] = r.brain.think(sim, h, DT)
		elif r.guest or r.id == Net.local_id:
			turns[r.slot] = float(local_turns.get(r.id, 0.0))
		else:
			turns[r.slot] = _next_input(r)
	sim.step(turns)
	for e: Array in sim.events:
		_on_event(e)
	_trail_in -= 1
	if _trail_in <= 0:
		_trail_in = TRAIL_TICKS
		_send_trail()
	if sim.over() or sim.time() > ROUND_MAX:
		_send_trail()
		_end_round()

func _on_event(e: Array) -> void:
	var kind := int(e[0])
	var slot := int(e[1])
	var arg := int(e[2])
	var pos: Vector2 = e[3]
	match kind:
		SwerveSim.Ev.CRASH:
			stats.crashes += 1
			var r := rec_at(slot)
			if r != null:
				r.crashes += 1
			if sim.crash_log.size() == 1:
				stats.first_crash = float(stats.first_crash) + sim.time()
			print("[swerve-host] %s crashed at %.1f s into %s (%d left)" % [r.name if r != null else "?", sim.time(),
				_what(slot, arg), sim.alive_count()])
		SwerveSim.Ev.ORB_TAKE:
			stats.orbs += 1
			if arg == SwerveSim.Orb.WIPE:
				stats.wipes += 1
			# The orb's id travels in `arg`'s place for takes: [kind, slot, orb kind, pos, id].
			Net.broadcast([Proto.SW_EVENT, kind, slot, arg, pos, int(e[4])])
			return
		SwerveSim.Ev.CUT:
			stats.cuts += 1
			var cr := rec_at(slot)
			var vr := rec_at(arg)
			if cr != null:
				cr.cuts += 1
			if cr != null and vr != null:
				print("[swerve-host] %s CUT OFF %s (+%d)%s" % [cr.name, vr.name, SwerveSim.CUT_BONUS,
					" as a spirit" if sim.head(slot) != null and not sim.head(slot).alive else ""])
		SwerveSim.Ev.SPIRIT:
			stats.spirits += 1
		SwerveSim.Ev.BURST:
			stats.bursts += 1
		SwerveSim.Ev.DUEL:
			stats.duels += 1
		SwerveSim.Ev.SQUEEZE:
			stats.squeezes += 1
		SwerveSim.Ev.NEAR:
			stats.nears += 1
		SwerveSim.Ev.GAP:
			return  # the trail shows it
		SwerveSim.Ev.WIPE:
			# Trail already sent stays drawn until this arrives; strokes start over.
			pass
	Net.broadcast([Proto.SW_EVENT, kind, slot, arg, pos, sim.tick])

func _what(slot: int, by: int) -> String:
	if by == -2:
		return "the wall"
	if by == -3:
		return "an obstacle"
	if by == slot:
		return "its own trail"
	var r := rec_at(by)
	return "%s's trail" % (r.name if r != null else "a")

func rec_at(slot: int) -> Rec:
	if slot < 0 or slot >= slot_ids.size():
		return null
	return players.get(int(slot_ids[slot]))

## A snapshot row: [slot, pos, ang, speed, turn, width, flags, ack, fx].
const F_ALIVE := 1
const F_GAP := 2
const F_GHOST := 4
const F_WRAP := 8
const F_REVERSE := 16
const F_SPIRIT := 32

static func head_row(sim_: SwerveSim, h: SwerveSim.Head, ack: int) -> Array:
	var flags := 0
	if h.alive:
		flags |= F_ALIVE
	if h.in_gap():
		flags |= F_GAP
	if h.fx.has(SwerveSim.Orb.GHOST):
		flags |= F_GHOST
	if h.fx.has(SwerveSim.Orb.WRAP):
		flags |= F_WRAP
	if h.fx.has(SwerveSim.Orb.RIVAL_REVERSE):
		flags |= F_REVERSE
	if h.spirit:
		flags |= F_SPIRIT
	var fx := PackedFloat32Array()
	fx.resize(8)
	for k: int in h.fx:
		if k < 8:
			fx[k] = float(h.fx[k])
	return [h.slot, h.pos, h.ang, sim_.speed_of(h) * (SwerveSim.SPIRIT_MUL if h.spirit else 1.0), h.turn, SwerveSim.width_of(h), flags, ack, fx, sim_.burst_state(h)]

func _send_snapshot() -> void:
	if sim.heads.is_empty():
		return
	var rows: Array = []
	for h in sim.heads:
		var r := rec_at(h.slot)
		rows.append(head_row(sim, h, r.ack if r != null else -1))
	Net.broadcast([Proto.SW_SNAP, sim.tick, rows], false)

## Only the points laid since the last send, per stroke.
func _send_trail() -> void:
	var pieces: Array = []
	for s in sim.strokes:
		var n := s.pts.size()
		if n > s.sent or (s.closed and not _closed_sent.has(s)):
			pieces.append([s.slot, s.no, s.sent, s.pts.slice(s.sent), s.ticks.slice(s.sent), s.width, s.closed, s.spirit])
			stats.trail_pts += n - s.sent
			s.sent = n
			if s.closed:
				_closed_sent[s] = true
	if not pieces.is_empty():
		Net.broadcast([Proto.SW_TRAIL, sim.tick, pieces])

var _closed_sent := {}

# --- Rounds ----------------------------------------------------------------------------------

func skip() -> void:
	if phase == Phase.WARMUP or phase == Phase.MATCH_END or phase == Phase.ROUND_END:
		left = minf(left, 0.0)

func _new_match() -> void:
	round = 0
	last_winner = -1
	for r: Rec in players.values():
		r.score = 0
		r.wins = 0
		r.cuts = 0
		r.crashes = 0
	_start_round()

func _pregen() -> void:
	if _task >= 0 or _pre != null:
		return
	_pre_n = clampi(_round_players().size(), 2, 8)
	_pre_seed = _next_seed
	_task = WorkerThreadPool.add_task(_build_pre)

func _build_pre() -> void:
	_pre = SwerveArena.generate(_pre_seed, _pre_n, (_theme + round) % SwerveArena.THEMES.size())

func shutdown() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

func _round_players() -> Array:
	var list: Array = players.values()
	list.sort_custom(func(a: Rec, b: Rec) -> bool:
		if a.bot != b.bot:
			return not a.bot
		return a.id < b.id)
	return list.slice(0, 8)

func _start_round() -> void:
	round += 1
	fill_bots()
	var list := _round_players()
	var n := maxi(2, list.size())
	var t0 := Time.get_ticks_usec()
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	if _pre != null and _pre_n == n and _pre_seed == _next_seed:
		arena = _pre
	else:
		arena = SwerveArena.generate(_next_seed, n, (_theme + round - 1) % SwerveArena.THEMES.size())
	_pre = null
	stats.gen_ms_max = maxf(float(stats.gen_ms_max), (Time.get_ticks_usec() - t0) / 1000.0)
	var seed := _next_seed
	_next_seed = (_next_seed * 7 + 7919) % 1000003
	# Everyone gets a new start spot each round.
	list.shuffle()
	slot_ids = PackedInt64Array()
	var slots: Array = []
	for r: Rec in players.values():
		r.in_round = false
		r.slot = -1
		r.round_pts = 0
		r.place = 0
		r.inputs.clear()
		r.ack = -1
		r.last_turn = 0.0
		if r.bot:
			r.brain = SwerveBot.new(SwerveConfig.bot_skill(), _rng.randi())
	for i in range(list.size()):
		var r: Rec = list[i]
		r.in_round = true
		r.slot = i
		slot_ids.append(r.id)
		slots.append(i)
	local_turns.clear()
	sim = SwerveSim.new()
	sim.orbs_on = SwerveConfig.orbs
	sim.start(arena, slots, seed + 17)
	_closed_sent.clear()
	target = SwerveConfig.target_for(list.size())
	phase = Phase.COUNTDOWN
	left = COUNTDOWN_TIME + (0.8 if round == 1 else 0.0)
	Net.broadcast([Proto.SW_SETUP, setup()])
	_send_roster()
	_send_snapshot()
	_send_flow()
	print("[swerve-host] round %d of match %d: %d heads on \"%s\" (seed %d, attempt %d, spread %s, hash %s), target %d" % [
		round, match_no, list.size(), arena.name, seed, arena.attempt, _spread_text(), arena.geometry_hash(), target])

func _spread_text() -> String:
	var s := arena.spread()
	return "%.2f/%.2f/%.2f" % [s[0], s[1], s[2]]

func _check_end() -> void:
	if phase == Phase.PLAY and sim.over():
		_end_round()

func _end_round() -> void:
	if phase != Phase.PLAY:
		return
	stats.rounds += 1
	stats.round_time = float(stats.round_time) + sim.time()
	var winner: Rec = null
	var firsts := 0
	for h in sim.heads:
		var r := rec_at(h.slot)
		if r == null:
			continue
		r.round_pts = h.points
		r.score += h.points
		r.place = h.place if h.place > 0 else 1
		if h.alive or h.place == 1:
			firsts += 1
			if winner == null or h.points > winner.round_pts:
				winner = r
	# The last ones out together (a head-on crash, or the clock): a draw.
	if firsts > 1:
		winner = null
	if winner != null:
		winner.wins += 1
	last_winner = winner.id if winner != null else -1
	var rows: Array = []
	for r: Rec in players.values():
		if r.in_round:
			rows.append([r.id, r.round_pts, r.score, r.place])
	var champ := _champion()
	Net.broadcast([Proto.SW_ROUND, rows, last_winner, champ != null])
	print("[swerve-host] round %d over at %.1f s: %s (%s)" % [round, sim.time(), winner.name + " survives" if winner != null else "nobody survives",
		", ".join(_standings().map(func(r: Rec) -> String: return "%s %d" % [r.name, r.score]))])
	if champ != null:
		phase = Phase.MATCH_END
		left = MATCH_END_TIME * (2.0 if Party.active() else 1.0)
		stats.matches += 1
		Net.broadcast([Proto.SW_RESULTS, _podium(champ)])
		print("[swerve-host] match won by %s with %d (target %d)" % [champ.name, champ.score, target])
		_report_ladder(champ)
		match_no += 1
	else:
		phase = Phase.ROUND_END
		left = ROUND_END_TIME
	_send_roster()
	_send_flow()

## The target reached with a LEAD-point lead over everyone else. So a big
## field can't chase a 2-point gap for ever, the lead stops mattering once
## the leader is a full round's points past the target (and still ahead).
func _champion() -> Rec:
	var order := _standings()
	if order.is_empty():
		return null
	var top: Rec = order[0]
	var second := (order[1] as Rec).score if order.size() > 1 else 0
	if top.score >= target and top.score - second >= LEAD:
		return top
	if top.score >= target + overtime() and top.score > second:
		return top
	return null

## Points past the target after which any lead wins.
func overtime() -> int:
	return maxi(4, players.size() - 1)

func _standings() -> Array:
	var list: Array = players.values()
	list.sort_custom(func(a: Rec, b: Rec) -> bool:
		if a.score != b.score:
			return a.score > b.score
		if a.wins != b.wins:
			return a.wins > b.wins
		return a.id < b.id)
	return list

func _podium(champ: Rec) -> Array:
	var rows: Array = []
	for r: Rec in _standings():
		rows.append([r.id, r.name, r.color, r.bot, r.score, r.wins, r.crashes, r == champ, r.cuts])
	return rows

func _report_ladder(champ: Rec) -> void:
	if not SwerveConfig.is_quick() or _had_people or humans() != 1 or not players.has(Net.local_id):
		return
	var won := champ.id == Net.local_id
	ladder_level = SkillLadder.report(SwerveConfig.LADDER_ID, won)
	print("[swerve-host] quick game %s: next quick game has %s" % ["won" if won else "lost", SkillLadder.label(SwerveConfig.LADDER_ID)])
	fill_bots()

func summary() -> String:
	var starved := 0
	for r: Rec in players.values():
		if not r.bot:
			starved += r.starved
	return "rounds %d matches %d avg_round %.1f first_crash %.1f crashes %d orbs %d wipes %d duels %d squeezes %d nears %d inputs %d starved %d skipped %d rejected %d trail_pts %d gen_ms_max %.0f players %d cuts %d spirits %d bursts %d" % [
		stats.rounds, stats.matches, float(stats.round_time) / maxf(1.0, stats.rounds), float(stats.first_crash) / maxf(1.0, stats.rounds),
		stats.crashes, stats.orbs, stats.wipes, stats.duels, stats.squeezes, stats.nears, stats.inputs, starved, stats.skipped,
		stats.rejected, stats.trail_pts, float(stats.gen_ms_max), players.size(), stats.cuts, stats.spirits, stats.bursts]
