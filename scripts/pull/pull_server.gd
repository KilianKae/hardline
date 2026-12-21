class_name PullServer
extends RefCounted
## Host-only Timberline authority. Physics engines are not deterministic
## from one machine to the next, so nobody re-runs anybody's pull: the
## machine whose turn it is simulates it (PullTurn) and streams every
## block's transform (P_PULL, 30 Hz). The host keeps the tower between
## turns (the frames a turn ended on), checks every streamed frame for a
## fall itself (PullTower.fallen against the turn's start), runs the turn
## clock and relays the stream to everyone else (P_SNAP). A turn ends with
## P_DONE: the tower stood (it becomes the next turn's start) or it fell.
## Bots and hot-seat guests take their turns on the host.
##
## Flow: lobby (people join) -> build (a fresh tower settles on the host)
## -> turns until it falls -> fall (everyone watches it go) -> results ->
## the next round, a new match after the last one. Whoever topples the
## tower (or runs out of time after touching a block; untouched is a pass,
## once a round) takes a topple (everyone else still gets a point, kept
## for the results message). Fewest topples wins; clean pulls break ties.

enum Phase { LOBBY, BUILD, TURN, FALL, RESULTS }

const CAUSE_FELL := 0
const CAUSE_TIME := 1

const PTS_PULL := 1
const PTS_RISK_BONUS := 1
const PTS_TOPPLE := -3

const LOBBY := 9.0
const LOBBY_SOLO := 1.5
const JOIN_EXTEND := 6.0
const BUILD := 3.2

## Lag allowance past a turn's clock.
const TURN_GRACE := 1.5
## Once a block is down the clock stops; the turn-taker then has this long
## to report the tower stood (it waits PullTurn.SETTLE itself).
const SETTLE_MAX := 9.0
const FALL := 4.5
const RESULTS := 6.5
const FINAL_RESULTS := 11.0
const MAX_PLAYERS := 8

class Rec:
	var id := 0
	var name := ""
	var color := 0
	var color_pref := -1
	var bot := false
	var guest := false
	var points := 0
	var pulls := 0
	var falls := 0
	var place := 0

var game: Node
var players := {}  # id -> Rec
var order: Array[int] = []
var phase := Phase.LOBBY
var left := LOBBY
var setup := {}
var tower_state := PackedFloat32Array()
var turn_no := 0
var current := -1
var turn_limit := 0.0
var clock_stopped := false
var dims := PackedVector3Array()
var last_frames := PackedFloat32Array()
var last_loser := -1
var _turn_i := 0
var _turns_this_round := 0
var _start := PackedFloat32Array()
var _ref := PackedFloat32Array()
var _sel := -1
var _stage := 0
## The turn-taker took hold of a block this turn (or knocked one off).
var _touched := false
## Players who used their one idle pass this round (a person still finding
## the controls): id -> true.
var _passed := {}
var passes_given := 0
var _rejects := 0
var _rounds_played := 0
var _rng := RandomNumberGenerator.new()
var _beat := 0.0
## Blocks that came down this turn, from the streamed frames.
var _downs := PackedInt32Array()

func _init(g: Node) -> void:
	game = g
	_rng.randomize()
	PullConfig.ensure()
	setup = {"seed": PullConfig.seed if PullConfig.seed >= 0 else _rng.randi() % 100000, "layers": PullConfig.layers,
		"round": 1, "rounds": PullConfig.round_count(), "match": 1, "turn_time": PullConfig.turn_time}
	dims = PullTower.make_dims(int(setup.seed), int(setup.layers))
	tower_state = PullTower.initial_state(dims)
	left = _lobby_time()

func _lobby_time() -> float:
	if PullConfig.warmup >= 0.0:
		return PullConfig.warmup
	return LOBBY_SOLO if Net.members.is_empty() else LOBBY

# --- Players ----------------------------------------------------------------------

## The host's player, its hot-seat guests (returns their ids) and the bots.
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
	while have < PullConfig.bot_count() and players.size() < MAX_PLAYERS:
		var id := Net.free_bot_id()
		Net.add_bot(id)
		_join(id, _free_bot_name(), true)
		have += 1

## A tree name no one at the table has yet, from a random start.
func _free_bot_name() -> String:
	var taken := {}
	for r: Rec in players.values():
		taken[r.name] = true
	var start := _rng.randi()
	for k in range(PullBot.NAMES.size()):
		var nm := PullBot.bot_name(start + k)
		if not taken.has(nm):
			return nm
	return PullBot.bot_name(start)

func _join(id: int, pname: String, bot: bool, guest := false) -> void:
	var rec := Rec.new()
	rec.id = id
	rec.name = pname
	rec.bot = bot
	rec.guest = guest
	if id == Net.local_id:
		rec.color_pref = Settings.color_pref
	_assign_color(rec)
	players[id] = rec
	if not id in order:
		order.append(id)
	if not bot and not guest:
		Net.send_to(id, [Proto.WELCOME, id, Proto.PROTOCOL, _full_state(id)])
	Net.broadcast([Proto.JOINED, id, rec.name, rec.color, bot], true, id)
	print("[pull-host] %s%s joined (%d players)" % [pname, " (bot)" if bot else "", players.size()])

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

func roster_rows() -> Array:
	var rows: Array = []
	for id in order:
		var r: Rec = players.get(id)
		if r != null:
			rows.append([r.id, r.name, r.color, r.bot, r.points, r.pulls, r.falls, r.guest])
	return rows

func _full_state(id: int) -> Dictionary:
	return {"game": "pull", "setup": setup, "phase": phase, "left": left, "roster": roster_rows(), "you": id,
		"turn": turn_no, "current": current, "limit": turn_limit, "tower": tower_state, "stopped": clock_stopped}

func remove_player(id: int) -> void:
	if not players.erase(id):
		return
	var at := order.find(id)
	order.erase(id)
	Net.broadcast([Proto.LEFT, id])
	if at >= 0 and at < _turn_i:
		_turn_i -= 1
	if id == current and phase == Phase.TURN:
		# Whatever they did is undone: the next player gets the tower as it was.
		print("[pull-host] %d left on their turn: the tower goes back" % id)
		tower_state = _start
		_start_turn(false)
	if order.is_empty():
		phase = Phase.LOBBY
		left = LOBBY

func _on_hello(from: int, pname: String) -> void:
	if players.has(from):
		return
	if players.size() >= MAX_PLAYERS:
		for r: Rec in players.values():
			if r.bot and r.id != current:
				remove_player(r.id)
				Net.remove_bot(r.id)
				break
	if players.size() >= MAX_PLAYERS:
		Net.refuse(from, "The game is full")
		return
	Net.accept(from)
	_join(from, Settings.clean_name(pname), false)
	if phase == Phase.LOBBY:
		left = maxf(left, JOIN_EXTEND)
		_send_flow()

# --- Messages ------------------------------------------------------------------------

func handle(from: int, msg: Array) -> void:
	var kind: int = msg[0]
	if kind == Proto.HELLO:
		_on_hello(from, str(msg[2]))
		return
	var rec: Rec = players.get(from)
	if rec == null:
		return
	match kind:
		Proto.P_PULL: _on_pull(from, msg)
		Proto.P_DONE: _on_done(from, int(msg[1]), int(msg[2]), msg[3])
		Proto.LOOK:
			rec.color_pref = clampi(int(msg[1]), -1, 7)
			_assign_color(rec)
			Net.broadcast([Proto.LOOK_SET, rec.id, rec.color, 0])

func _on_pull(from: int, msg: Array) -> void:
	var turn := int(msg[1])
	var frames: PackedFloat32Array = msg[7]
	if frames.size() != dims.size() * PullTower.STRIDE:
		return
	# The host's own build settle streams as turn -1.
	var building := phase == Phase.BUILD and turn == -1 and from == Net.local_id
	var turning := (phase == Phase.TURN or phase == Phase.FALL) and turn == turn_no and from == current
	if not building and not turning:
		return
	var stage := int(msg[3])
	var sel := int(msg[4])
	if turning and phase == Phase.TURN:
		last_frames = frames
		if sel >= 0 and sel < dims.size() and stage <= PullTurn.Stage.LOWER:
			_sel = sel
		if stage >= PullTurn.Stage.SETTLE and stage != PullTurn.Stage.FALLING and not clock_stopped:
			clock_stopped = true
			left = SETTLE_MAX
			_ref = _start.duplicate()
			if _sel >= 0:
				for k in range(PullTower.STRIDE):
					_ref[_sel * PullTower.STRIDE + k] = frames[_sel * PullTower.STRIDE + k]
			Net.broadcast([Proto.P_FLOW, int(phase), -1.0])
		_stage = stage
		if stage >= PullTurn.Stage.PULL:
			_touched = true
		PullTower.gather(_downs, PullTower.came_down(_start, frames, _sel, _ref if clock_stopped else PackedFloat32Array()))
		if _downs.size() >= PullTower.TOPPLE_BLOCKS:
			_fell(CAUSE_FELL, _downs[0])
	# Everyone else sees it (the host's own scene simulates bots and itself).
	var except := from if Net.members.has(from) else Net.local_id
	Net.broadcast([Proto.P_SNAP, turn, int(msg[2]), stage, sel, msg[5], float(msg[6]), frames], false, except)

func _on_done(from: int, turn: int, result: int, frames: PackedFloat32Array) -> void:
	if phase != Phase.TURN or turn != turn_no or from != current:
		return
	if result != 0:
		_fell(CAUSE_FELL, _downs[0] if not _downs.is_empty() else -1)
		return
	if frames.size() != _start.size() or not _valid_end(frames):
		_rejects += 1
		print("[pull-host] %d's turn end refused" % from)
		return
	_accept(frames)

## A finished turn: nothing fell, and exactly the block taken is now on top
## (higher than it started by at least a layer).
func _valid_end(frames: PackedFloat32Array) -> bool:
	if _sel < 0:
		return false
	# Strays (one or two blocks knocked loose, now cleared away) are fine.
	var all := _downs.duplicate()
	PullTower.gather(all, PullTower.came_down(_start, frames, _sel))
	if all.size() >= PullTower.TOPPLE_BLOCKS:
		return false
	# The block taken is on top now, or it slid off once set down and was cleared.
	return PullTower.pos_of(frames, _sel).y > PullTower.pos_of(_start, _sel).y + 0.8 * PullTower.H \
		or (PullTower.is_out(frames, _sel) and not PullTower.is_out(_start, _sel))

func _pull_points(block_i: int) -> int:
	if block_i < 0 or _start.is_empty():
		return PTS_PULL
	var layers := PullTower.layers_of(_start)
	var low_layer := false
	for li in range(layers.size()):
		if block_i in layers[li]:
			low_layer = li < maxi(1, layers.size() / 2)
			break
	var xf := PullTower.xf_of(_start, block_i)
	var lat := absf(xf.origin.z) if PullTower.along_x(xf) else absf(xf.origin.x)
	var side_block := lat > PullTower.W * 0.5
	return PTS_PULL + (PTS_RISK_BONUS if (side_block or low_layer) else 0)

func _accept(frames: PackedFloat32Array) -> void:
	tower_state = frames
	var r: Rec = players.get(current)
	if r != null:
		r.pulls += 1
		r.points += _pull_points(_sel)
	_turn_i += 1
	_turns_this_round += 1
	_start_turn(true)

func _fell(cause: int, block: int) -> void:
	if phase != Phase.TURN:
		return
	phase = Phase.FALL
	left = FALL
	last_loser = current
	var who: Rec = players.get(current)
	if who != null:
		who.falls += 1
		who.points += PTS_TOPPLE
	print("[pull-host] round %d: %s %s after %d turns (%.0f s in)" % [int(setup.round), who.name if who != null else "?",
		"toppled the tower" if cause == CAUSE_FELL else "ran out of time", _turns_this_round, Time.get_ticks_msec() / 1000.0])
	Net.broadcast([Proto.P_FELL, turn_no, current, cause, block])
	_send_flow()

# --- Flow ---------------------------------------------------------------------------

func tick(dt: float) -> void:
	left -= dt
	# The clock once a second, reliable so it stays in order with phase changes:
	# it also keeps the turn-taker (sent no relayed frames) from timing out.
	_beat += dt
	if _beat >= 1.0:
		_beat = 0.0
		Net.broadcast([Proto.P_FLOW, int(phase), -1.0 if phase == Phase.TURN and clock_stopped else left])
	match phase:
		Phase.LOBBY:
			if left <= 0.0 and not order.is_empty():
				_start_match()
		Phase.BUILD:
			if left <= 0.0:
				var s: PackedFloat32Array = game.call("host_settled")
				if s.size() == dims.size() * PullTower.STRIDE:
					tower_state = s
				_turn_i = _first_turn_index()
				_turns_this_round = 0
				_passed.clear()
				_start_turn(true)
		Phase.TURN:
			if not clock_stopped and left <= -TURN_GRACE:
				if _may_pass():
					_pass()
				else:
					_fell(CAUSE_TIME, -1)
			elif clock_stopped and left <= 0.0:
				# No word from the turn-taker: the last frames decide.
				if last_frames.size() == _start.size() and _valid_end(last_frames):
					_accept(last_frames)
				else:
					_fell(CAUSE_FELL, -1)
		Phase.FALL:
			if left <= 0.0:
				_end_round()
		Phase.RESULTS:
			if left <= 0.0:
				_next_round()

func _send_flow() -> void:
	Net.broadcast([Proto.P_FLOW, int(phase), left])

func skip_lobby() -> void:
	if phase == Phase.LOBBY:
		left = 0.0

func skip_results() -> void:
	if phase == Phase.RESULTS:
		left = 0.0

func _start_match() -> void:
	order.shuffle()
	# Alone with bots: you go first (the first pull is the fun; no waiting
	# through three bot turns to get there).
	if Net.members.is_empty() and order.has(Net.local_id) and not players.get(Net.local_id).bot:
		order.erase(Net.local_id)
		order.push_front(Net.local_id)
	for r: Rec in players.values():
		r.points = 0
		r.pulls = 0
		r.falls = 0
	last_loser = -1
	_start_build()

func _start_build() -> void:
	phase = Phase.BUILD
	left = BUILD
	if int(setup.round) > 1 or int(setup.match) > 1 or PullConfig.seed < 0:
		setup.seed = _rng.randi() % 100000
	dims = PullTower.make_dims(int(setup.seed), int(setup.layers))
	tower_state = PullTower.initial_state(dims)
	turn_no += 1
	current = -1
	Net.broadcast([Proto.P_SETUP, setup.duplicate()])
	game.call("host_build", int(setup.seed), int(setup.layers))
	_send_flow()

## The last round's loser starts the next one (the first round: the order's first).
func _first_turn_index() -> int:
	var at := order.find(last_loser)
	return at if at >= 0 else 0

## Time ran out before a person touched a block: the first time in a round
## that is a pass (the tower is unchanged, the next player goes), not a loss.
func _may_pass() -> bool:
	var r: Rec = players.get(current)
	return r != null and not r.bot and not _touched and _downs.is_empty() and not _passed.has(current)

func _pass() -> void:
	_passed[current] = true
	passes_given += 1
	print("[pull-host] %d passed (idle, once a round)" % current)
	tower_state = _start
	_turn_i += 1
	_turns_this_round += 1
	_start_turn(true)

func _start_turn(advance: bool) -> void:
	if order.is_empty():
		return
	_touched = false
	if not advance:
		_turn_i = _turn_i % order.size()
	phase = Phase.TURN
	current = order[_turn_i % order.size()]
	turn_no += 1
	turn_limit = PullTurn.limit_for(float(setup.get("turn_time", PullConfig.turn_time)), _turns_this_round, order.size())
	left = turn_limit
	clock_stopped = false
	_start = tower_state
	_downs = PackedInt32Array()
	_ref = tower_state
	_sel = -1
	_stage = 0
	last_frames = PackedFloat32Array()
	Net.broadcast([Proto.P_TURN, turn_no, current, turn_limit, tower_state])
	_send_flow()

## Rows in final order: [id, name, color, points, pulls, falls, bot, place, lost_this_round].
func result_rows() -> Array:
	var rs: Array = []
	for id in order:
		if players.has(id):
			rs.append(players[id])
	# Most points wins (+1 per pull, +2 risky side/low pull, -3 topple);
	# fewest topples then most clean pulls break ties.
	rs.sort_custom(func(a: Rec, b: Rec) -> bool:
		if a.points != b.points:
			return a.points > b.points
		if a.falls != b.falls:
			return a.falls < b.falls
		return a.pulls > b.pulls)
	var rows: Array = []
	for i in range(rs.size()):
		var r: Rec = rs[i]
		# Ties share a place.
		r.place = i + 1
		if i > 0:
			var p: Rec = rs[i - 1]
			if p.points == r.points and p.pulls == r.pulls and p.falls == r.falls:
				r.place = p.place
		rows.append([r.id, r.name, r.color, r.points, r.pulls, r.falls, r.bot, r.place, r.id == last_loser])
	return rows

func _end_round() -> void:
	phase = Phase.RESULTS
	_rounds_played += 1
	var final := int(setup.round) >= int(setup.rounds)
	left = FINAL_RESULTS if final else RESULTS
	Net.broadcast([Proto.P_RESULTS, result_rows(), final])
	_send_flow()

func _next_round() -> void:
	if int(setup.round) >= int(setup.rounds):
		setup.match = int(setup.match) + 1
		setup.round = 1
		_start_match()
	else:
		setup.round = int(setup.round) + 1
		_start_build()

func summary() -> String:
	var parts: Array = []
	for row: Array in result_rows():
		parts.append("%s %dp %d pulls %d falls" % [row[1], row[3], row[4], row[5]])
	return "round %d/%d, match %d, %s, turn %d, rounds played %d, rejects %d, passes %d: %s" % [int(setup.round), int(setup.rounds),
		int(setup.match), Phase.keys()[phase], turn_no, _rounds_played, _rejects, passes_given, ", ".join(parts)]
