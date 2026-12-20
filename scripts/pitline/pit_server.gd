class_name PitServer
extends RefCounted
## Host-only Pitline authority. There is no shared physics: every peer rolls
## its own ball on its own board (PitSim), reports it 20 times a second
## (M_STATE) and claims each checkpoint and the finish with its own race
## clock (M_CHECK, M_FINISH). The host checks each claim against what it
## knows: the right checkpoint next, the reported ball near it, a time no
## faster than the line allows between checkpoints, and close to the host's
## own clock (a client starts when the GO reaches it, so it can only be
## behind, by about its lag). A claim that fails puts the claimant back
## (M_RESET). Ghost positions go out in M_SNAP.
##
## Rounds: warm-up (free rolling while people join) -> countdown -> race ->
## results -> the next maze. The first ball in the goal cup wins the round
## (by claimed time: a short window lets a faster claim still in flight
## win); the others get FINISH_GRACE to finish for places, counted from the
## first person's finish (bots alone don't start it while people race). First to `wins`
## round wins takes the match, and a new match starts on the next maze.
##
## Mazes: fresh by default (PitConfig.maze "fresh"): a new generated board
## every round (PitGen), easy at the start of a match and harder as it goes
## (`tier_for`). The next board is searched for on a worker thread while
## the current round is raced (PitPicker: built, then raced by the human
## models, kept only inside its tier's band). setup carries the maze id
## (generator version, tier, seed), its rows and their hash ("geo"): a
## client races the host's rows and rebuilds them from the seed to prove
## the generator gives the same board everywhere ([pit-geo] lines).
## Classic: the three handmade mazes in turn.

enum Phase { WARMUP, COUNTDOWN, RACE, RESULTS }

const WARMUP := 10.0
const WARMUP_SOLO := 2.5
const JOIN_EXTEND := 6.0
const COUNTDOWN := 3.0
const ROUND_LIMIT := 180.0
const FINISH_GRACE := 10.0
const CLAIM_WINDOW := 0.6
const RESULTS := 7.0
const MATCH_RESULTS := 10.0
const SNAP_INTERVAL := 0.05
## Fastest the ball may average along the line between two claims (m/s).
const V_MAX := 1.0
## How far behind the host clock a claim may be (lag), and ahead (jitter).
## A peer that started rolling late (it loaded after the GO) gets that
## much more behind, up to START_MAX.
const LAG_MAX := 1.5
const AHEAD_MAX := 0.3
const START_MAX := 3.0
## The reported ball must be this close to what it claims.
const NEAR := 0.07
const MAX_PLAYERS := 8

class Rec:
	var id := 0
	var name := ""
	var color := 0
	var color_pref := -1
	var bot := false
	var guest := false
	var wins := 0
	var in_round := false
	var cp := 0
	var cp_time := 0.0
	var finished := false
	var time := 0.0
	var falls := 0
	var pos := Vector2.ZERO
	var state := 0
	var progress := 0.0
	var heard := false
	## Race time (host clock) when this ball was first reported rolling: a
	## peer whose scene loaded after the GO starts its clock that late.
	var start_off := -1.0
	var place := 0

var game: Node
var players := {}  # id -> Rec
var phase := Phase.WARMUP
var left := WARMUP
var setup := {}
var race_t := 0.0
var maze: PitMaze
var _first_at := -1.0
## The finish grace is running; a person (not a bot) has finished.
var _grace := false
var _people_done := false
var _winner := -1
## Players who finished this round and then left: their time still counts
## (a winner who leaves keeps the round; nobody inherits it).
var _gone: Array[Rec] = []
var _snap_in := 0.0
var _match_over := false
var _rejects := 0
var _rng := RandomNumberGenerator.new()
## Wall clock at the GO (now()).
var _go_wall := 0.0
## Fresh mazes: the search for the next round's board, and for round 1 of
## the next match in case this round ends it (a different tier).
var fresh := false
var _picker: PitPicker = null
var _picker_new: PitPicker = null
var _fresh_log: Array[String] = []

## A search for round 1's board the menu starts while you look at it, so
## the board you warm up on is the one you race (PitServer takes it over).
static var head_start: PitPicker

## The menu: start looking for a first board (tier 0, a random seed).
static func start_head_start() -> void:
	stop_head_start()
	head_start = PitPicker.new(PitMazes.tier_for(1, 1), _first_seed(randi_range(1, 999999)), PitConfig.last_first())

## A first seed whose wood is not the last launch's (the wood follows the
## seed; the layout is checked by the search).
static func _first_seed(seed: int) -> int:
	var avoid := str(PitConfig.last_first().get("theme", ""))
	var s := seed
	while PitGen.THEMES[posmod(s, PitGen.THEMES.size())] == avoid:
		s += 1
	return s

## The menu closed without starting a game: stop looking.
static func stop_head_start() -> void:
	if head_start != null:
		head_start.stop()
		head_start = null

func _init(g: Node) -> void:
	game = g
	_rng.randomize()
	PitConfig.ensure()
	fresh = PitConfig.maze == PitMazes.FRESH
	setup = {"maze": PitConfig.maze, "round": 1, "match": 1, "wins": PitConfig.wins, "jolts": PitConfig.jolts}
	var hs := head_start
	head_start = null
	if hs != null and (not fresh or PitConfig.seed >= 0 or hs.tier != tier_for(1)):
		hs.stop()
		hs = null
	if fresh and hs != null and (hs.done() or hs.take().maze != null):
		# The menu already looked for the first board: warm up on the race
		# board (if the search is still going, it may yet find a better one).
		if hs.done():
			maze = _settle(hs)
		else:
			maze = hs.take().maze
			_picker = hs
		PitMazes.put(maze)
	elif fresh:
		if hs != null:
			hs.stop()
		# The first board is built now (the game is loading anyway) and
		# judged during the warm-up; if it is out of its band, the
		# countdown starts on the best of a few more.
		var seed := PitConfig.seed if PitConfig.seed >= 0 else _first_seed(_rng.randi_range(1, 999999))
		maze = PitMazes.get_maze(PitMazes.fresh_id(tier_for(1), seed))
		_picker = PitPicker.new(tier_for(1), seed, PitConfig.last_first() if PitConfig.seed < 0 else null)
	else:
		maze = PitMazes.get_maze(PitConfig.maze)
	_stamp()
	left = _warmup_time()

## The tier of a round's fresh maze (PitMazes.tier_for).
func tier_for(round: int) -> int:
	return PitMazes.tier_for(round, int(setup.get("wins", PitConfig.wins)))

## Puts the maze, its rows and their hash in setup.
func _stamp() -> void:
	setup.maze = maze.id
	setup.geo = maze.geo
	if maze.fresh:
		setup.rows = Array(maze.rows)
	else:
		setup.erase("rows")
	print("[pit-geo] host %s geo %08x" % [maze.id, maze.geo])

## The search's pick (null: none judged yet), stopped; logged.
func _settle(p: PitPicker) -> PitMaze:
	if p == null:
		return null
	var r := p.take()
	p.stop()
	print("[pit-host] fresh maze search, tier %d: %s%s" % [p.tier, "; ".join(r.log), "" if r.done else " (still going: took the best so far)"])
	for l: String in r.log:
		_fresh_log.append(l)
	return r.maze

## Stops any search (the game is going away).
func shutdown() -> void:
	for p in [_picker, _picker_new]:
		if p != null:
			p.stop()
	_picker = null
	_picker_new = null

func _warmup_time() -> float:
	if PitConfig.warmup >= 0.0:
		return PitConfig.warmup
	return WARMUP_SOLO if Net.members.is_empty() else WARMUP

static func now() -> float:
	return Net.now()

# --- Players -------------------------------------------------------------------

## The host's own player, its couch guests (returns their ids) and the bots.
func add_local(id: int, pname: String, guest_names := PackedStringArray()) -> Array:
	_join(id, pname, false)
	var ids: Array = []
	for n in guest_names:
		if players.size() >= MAX_PLAYERS:
			break
		var gid := Net.free_bot_id()
		Net.add_bot(gid)
		_join(gid, n, false, true)
		ids.append(gid)
	fill_bots()
	return ids

func fill_bots() -> void:
	var have := 0
	for r: Rec in players.values():
		if r.bot:
			have += 1
	while have < PitConfig.race_bots() and players.size() < MAX_PLAYERS:
		var id := Net.free_bot_id()
		Net.add_bot(id)
		_join(id, _free_bot_name(id + _rng.randi() % 3), true)
		have += 1
	while have > PitConfig.race_bots():
		for r: Rec in players.values():
			if r.bot:
				remove_player(r.id)
				Net.remove_bot(r.id)
				break
		have -= 1

## A bot name nobody in the game has yet (starting from `i` in the list).
func _free_bot_name(i: int) -> String:
	var taken := {}
	for r: Rec in players.values():
		taken[r.name] = true
	for k in range(PitBot.NAMES.size()):
		var n := PitBot.bot_name(i + k)
		if not taken.has(n):
			return n
	return PitBot.bot_name(i)

func _join(id: int, pname: String, bot: bool, guest := false) -> void:
	var rec := Rec.new()
	rec.id = id
	rec.name = pname
	rec.bot = bot
	rec.guest = guest
	if id == Net.local_id:
		rec.color_pref = Settings.color_pref
	rec.in_round = phase == Phase.WARMUP or phase == Phase.COUNTDOWN
	_assign_color(rec)
	players[id] = rec
	if not bot and not guest:
		Net.send_to(id, [Proto.WELCOME, id, Proto.PROTOCOL, _full_state(id)])
	Net.broadcast([Proto.JOINED, id, rec.name, rec.color, bot], true, id)
	print("[pit-host] %s%s joined (%d players)" % [pname, " (bot)" if bot else "", players.size()])

func _assign_color(rec: Rec) -> void:
	var used := {}
	for r: Rec in players.values():
		if r.id != rec.id:
			used[r.color] = true
	if rec.color_pref >= 0 and not used.has(rec.color_pref):
		rec.color = rec.color_pref
		return
	for c in range(8):
		if not used.has(c):
			rec.color = c
			return
	rec.color = rec.id % 8

func _full_state(id: int) -> Dictionary:
	var roster: Array = []
	for r: Rec in players.values():
		roster.append([r.id, r.name, r.color, r.bot, r.wins, r.in_round])
	return {"game": "pitline", "setup": setup, "phase": phase, "left": left, "roster": roster, "you": id}

func remove_player(id: int) -> void:
	var rec: Rec = players.get(id)
	if rec != null and rec.finished and (phase == Phase.RACE or phase == Phase.RESULTS):
		_gone.append(rec)
	if players.erase(id):
		Net.broadcast([Proto.LEFT, id])
		_maybe_grace()
		_check_round_end()

func _on_hello(from: int, pname: String) -> void:
	if players.has(from):
		return
	if players.size() >= MAX_PLAYERS:
		# A bot gives up its seat.
		for r: Rec in players.values():
			if r.bot:
				remove_player(r.id)
				Net.remove_bot(r.id)
				break
	if players.size() >= MAX_PLAYERS:
		Net.refuse(from, "The game is full")
		return
	Net.accept(from)
	_join(from, Settings.clean_name(pname), false)
	if phase == Phase.WARMUP:
		left = maxf(left, JOIN_EXTEND)
		_send_flow()

# --- Messages --------------------------------------------------------------------

func handle(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if kind == Proto.HELLO:
		_on_hello(from, str(msg[2]))
		return
	var rec: Rec = players.get(from)
	if rec == null:
		return
	match kind:
		Proto.M_STATE:
			rec.pos = msg[2]
			rec.state = clampi(int(msg[4]), 0, 4)
			rec.progress = clampf(float(msg[5]), 0.0, 1.0)
			rec.heard = true
			if phase == Phase.RACE and rec.start_off < 0.0 and rec.state != PitSim.State.HOLD:
				rec.start_off = clampf(race_t, 0.0, START_MAX)
		Proto.M_CHECK: _on_check(rec, int(msg[1]), float(msg[2]))
		Proto.M_FALL:
			if phase == Phase.RACE and rec.in_round and not rec.finished:
				rec.falls += 1
			Net.broadcast([Proto.M_FELL, rec.id, int(msg[1])])
		Proto.M_FINISH: _on_finish(rec, float(msg[1]))
		Proto.LOOK:
			rec.color_pref = clampi(int(msg[1]), -1, 7)
			_assign_color(rec)
			Net.broadcast([Proto.LOOK_SET, rec.id, rec.color, 0])

## A claim's time: no faster than the line allows since the last accepted
## one, not ahead of the host's clock, not far behind it (allowing for a
## late start). "" if fine, else what failed. Ahead is checked against
## the wall clock too: a host that stalls loses physics time, and its
## guests must not be refused for that.
func _implausible(rec: Rec, t: float, from_s: float, to_s: float) -> String:
	var host_t := maxf(race_t, now() - _go_wall)
	if t > host_t + AHEAD_MAX:
		return "ahead of the host clock (%.2f s)" % host_t
	var late := maxf(0.0, rec.start_off)
	if t < race_t - late - LAG_MAX:
		return "behind the host clock (%.2f s, started %.2f s late)" % [race_t, late]
	if t - rec.cp_time < (to_s - from_s) / V_MAX:
		return "faster than the line allows"
	return ""

func _on_check(rec: Rec, cp: int, t: float) -> void:
	if phase != Phase.RACE or not rec.in_round or rec.finished:
		return
	if cp < rec.cp:
		return  # a repeat
	var ok := cp == rec.cp and cp < maze.checkpoints.size()
	var why := ""
	if ok:
		var from_s := maze.cp_s[rec.cp - 1] if rec.cp > 0 else 0.0
		why = _implausible(rec, t, from_s, maze.cp_s[cp])
		if why == "" and rec.heard and rec.pos.distance_to(maze.checkpoints[cp]) >= NEAR + PitMaze.CP_R:
			why = "ball %.3f m away" % rec.pos.distance_to(maze.checkpoints[cp])
		ok = why == ""
	if not ok:
		_reject(rec, "checkpoint %d at %.2f s (%s)" % [cp + 1, t, why if why != "" else "out of order"])
		return
	rec.cp = cp + 1
	rec.cp_time = t
	Net.broadcast([Proto.M_CP, rec.id, cp, t])

func _on_finish(rec: Rec, t: float) -> void:
	if phase != Phase.RACE or not rec.in_round or rec.finished:
		return
	var why := "" if rec.cp == maze.checkpoints.size() else "checkpoints missing"
	if why == "":
		why = _implausible(rec, t, maze.cp_s[rec.cp - 1] if rec.cp > 0 else 0.0, maze.length)
	if why == "" and rec.heard and rec.pos.distance_to(maze.goal) >= NEAR:
		why = "ball %.3f m from the cup" % rec.pos.distance_to(maze.goal)
	if why != "":
		_reject(rec, "finish at %.2f s (%s)" % [t, why])
		return
	rec.finished = true
	rec.time = t
	Net.broadcast([Proto.M_FINISHED, rec.id, t])
	print("[pit-host] %s finished in %.2f s (%d falls)" % [rec.name, t, rec.falls])
	if _first_at < 0.0:
		_first_at = race_t
	if not rec.bot:
		_people_done = true
	_maybe_grace()
	_check_round_end()

## The FINISH_GRACE countdown starts with the first person in the cup, or
## with a bot's finish once no person is still racing: a new player beaten
## by a bot still gets to roll into the cup (they race on until the round
## limit), but nobody waits long for the last one.
func _maybe_grace() -> void:
	if phase != Phase.RACE or _grace or _first_at < 0.0:
		return
	if _people_done or not _people_racing():
		_grace = true
		left = minf(left, FINISH_GRACE)
		_send_flow()

func _people_racing() -> bool:
	for r: Rec in players.values():
		if not r.bot and r.in_round and not r.finished:
			return true
	return false

func _reject(rec: Rec, what: String) -> void:
	_rejects += 1
	print("[pit-host] %s: %s refused, back to checkpoint %d" % [rec.name, what, rec.cp])
	Net.send_to(rec.id, [Proto.M_RESET, rec.id, rec.cp])

# --- Flow --------------------------------------------------------------------------

func tick(dt: float) -> void:
	left -= dt
	if phase == Phase.RACE:
		race_t += dt
	_snap_in -= dt
	if _snap_in <= 0.0:
		_snap_in = SNAP_INTERVAL
		_send_snapshot()
	match phase:
		Phase.WARMUP:
			if left <= 0.0:
				_first_board()
				_start_countdown()
		Phase.COUNTDOWN:
			if left <= 0.0:
				_go()
		Phase.RACE:
			if _first_at >= 0.0 and _winner < 0 and race_t - _first_at >= CLAIM_WINDOW:
				_decide_winner()
			if left <= 0.0:
				_end_round()
		Phase.RESULTS:
			if left <= 0.0:
				_next_round()

func _send_snapshot() -> void:
	var rows: Array = []
	for r: Rec in players.values():
		if r.heard:
			rows.append([r.id, r.pos, r.state, r.progress, r.cp])
	Net.broadcast([Proto.M_SNAP, now(), rows], false)

func _send_flow() -> void:
	Net.broadcast([Proto.M_FLOW, int(phase), left])

func skip_warmup() -> void:
	if phase == Phase.WARMUP:
		left = 0.0

## Enter on the results screen: on to the next round (or match) now.
func skip_results() -> void:
	if phase == Phase.RESULTS:
		left = 0.0

func _start_countdown() -> void:
	phase = Phase.COUNTDOWN
	left = COUNTDOWN
	race_t = 0.0
	_first_at = -1.0
	_winner = -1
	_gone.clear()
	_grace = false
	_people_done = false
	if int(setup.get("round", 1)) == 1 and int(setup.get("match", 1)) == 1:
		PitConfig.remember_first(maze)
	for r: Rec in players.values():
		r.in_round = true
		r.cp = 0
		r.cp_time = 0.0
		r.finished = false
		r.time = 0.0
		r.falls = 0
		r.progress = 0.0
		r.heard = false
		r.start_off = -1.0
	_send_flow()

## Round 1 of a fresh game: the board judged during the warm-up, or a
## better one if it fell outside its band.
func _first_board() -> void:
	if not fresh or _picker == null:
		return
	var m := _settle(_picker)
	_picker = null
	if m != null and m.id != maze.id:
		maze = m
		PitMazes.put(m)
		_stamp()
		Net.broadcast([Proto.M_SETUP, setup.duplicate()])
		game.call("change_maze", maze.id)

func _go() -> void:
	phase = Phase.RACE
	left = ROUND_LIMIT
	race_t = 0.0
	_go_wall = now()
	_send_flow()
	if fresh:
		# Look for the next board while this one is raced.
		shutdown()
		var next := tier_for(int(setup.round) + 1)
		_picker = PitPicker.new(next, _rng.randi_range(1, 999999), maze)
		if tier_for(1) != next:
			_picker_new = PitPicker.new(tier_for(1), _rng.randi_range(1, 999999), maze)

func _check_round_end() -> void:
	if phase != Phase.RACE:
		return
	for r: Rec in players.values():
		if r.in_round and not r.finished:
			return
	if _winner < 0 and _first_at >= 0.0:
		_decide_winner()
	_end_round()

func _decide_winner() -> void:
	var best: Rec = null
	for r: Rec in _this_round():
		if r.finished and (best == null or r.time < best.time):
			best = r
	if best != null:
		_winner = best.id
		best.wins += 1

## Everyone in this round's table: the players, and finishers who left.
func _this_round() -> Array:
	var rs: Array = players.values()
	for r: Rec in _gone:
		if not players.has(r.id):
			rs.append(r)
	return rs

func _ranked(with_gone := false) -> Array:
	var rs: Array = _this_round() if with_gone else players.values()
	rs.sort_custom(func(a: Rec, b: Rec) -> bool:
		if a.finished != b.finished:
			return a.finished
		if a.finished:
			return a.time < b.time
		if a.cp != b.cp:
			return a.cp > b.cp
		return a.progress > b.progress)
	return rs

func _end_round() -> void:
	if _winner < 0 and _first_at >= 0.0:
		_decide_winner()
	phase = Phase.RESULTS
	var rows: Array = []
	var ranked := _ranked(true)
	_match_over = false
	for i in range(ranked.size()):
		var r: Rec = ranked[i]
		r.place = i + 1
		var here := players.has(r.id)
		rows.append([r.id, r.name if here else "%s (left)" % r.name, r.color, r.place, r.time if r.finished else 0.0, r.falls, r.wins, r.finished, r.cp, r.in_round])
		# A match is not won by someone who has gone.
		if here and r.wins >= int(setup.wins):
			_match_over = true
	left = MATCH_RESULTS if _match_over else RESULTS
	Net.broadcast([Proto.M_RESULTS, rows, _match_over])
	_send_flow()
	var w: Rec = null
	for r: Rec in ranked:
		if r.id == _winner:
			w = r
	print("[pit-host] round %d on %s (%s): %s%s" % [int(setup.round), maze.id, maze.name, ("%s wins in %.2f s" % [w.name, w.time]) if w != null else "nobody finished", " — match over" if _match_over else ""])

func _next_round() -> void:
	if _match_over:
		for r: Rec in players.values():
			r.wins = 0
		setup.match = int(setup.match) + 1
		setup.round = 1
	else:
		setup.round = int(setup.round) + 1
	if fresh:
		var use := _picker_new if _match_over and _picker_new != null else _picker
		var m := _settle(use)
		shutdown()
		if m == null:
			m = PitMazes.build_fresh(PitMazes.fresh_id(tier_for(int(setup.round)), _rng.randi_range(1, 999999)))
		PitMazes.put(m)
		maze = m
	else:
		maze = PitMazes.get_maze(PitMazes.next_id(str(setup.maze)))
	_stamp()
	Net.broadcast([Proto.M_SETUP, setup.duplicate()])
	game.call("change_maze", str(setup.maze))
	_start_countdown()

func summary() -> String:
	var parts: Array = []
	for r: Rec in _ranked():
		parts.append("%s %dW" % [r.name, r.wins])
	return "round %d, match %d, %s, rejects %d: %s" % [int(setup.round), int(setup.match), Phase.keys()[phase], _rejects, ", ".join(parts)]
