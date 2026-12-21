class_name StackServer
extends RefCounted
## Host-only Teeterline authority. There is no shared physics: every peer
## builds its own towers (StackTower) and reports each one ten times a
## second (S_STATE: every piece's place). The host relays each report to
## everyone else (S_TOWER) so rivals draw beside your tower, and keeps the
## score from what it can check itself:
## - Height is the host's own reading of the reported pieces, never the
##   number the peer claims.
## - Lives: every piece let go (S_PLACED, in deal order) must stay on the
##   tower or be lost. Pieces lost = max(the peer's own count, pieces let go
##   minus pieces in its latest reports), so not reporting a fall doesn't
##   save a life.
## - A race finish (S_FINISH) holds only if the host's own readings had the
##   tower over the ribbon for most of the hold time.
## - Hexes: a clean placement (S_CLEAN) of a piece that was let go fills a
##   pip, at most one per piece; a full meter rolls a hex here, and only a
##   ready hex can be sent (S_CURSE), at a rival still in the round.
## Rounds: warm-up -> countdown -> build -> results -> next round. Race:
## first to hold the ribbon wins, the rest by height. Survival: three lives,
## the last tower standing wins (then lives, then height). Round wins take
## the match.

enum Phase { WARMUP, COUNTDOWN, BUILD, RESULTS }

const WARMUP := 12.0
const WARMUP_SOLO := 3.0
const JOIN_EXTEND := 6.0
const COUNTDOWN := 3.0
const RACE_LIMIT := 120.0
const SURVIVAL_LIMIT := 180.0
const FINISH_GRACE := 2.5
const RESULTS := 8.0
const MATCH_RESULTS := 11.0
const BOARD_INTERVAL := 0.25
const FINISH := 15.0
## The host's reading may trail the claim (lag, a wobble): this much.
const HEIGHT_TOL := 0.35
## The host's readings must have been over the line this long of the hold.
const HOLD_SEEN := 2.0
const MAX_PLAYERS := 8
## A tower just hexed is spared the next one for this long (if anyone else can take it).
const HEX_BREATHER := 8.0
## Hard per-tower curse immunity cooldown so leaders in 6-8P lobbies aren't dogpiled.
const HEX_IMMUNITY := 6.0
## Pips every hex meter starts a round with: two clean drops (about 6 s)
## fill it, so the first hexes fly, and get explained, in the opening seconds.
const OPENING_CHARGE := 3
## Board row layout.
const B_ID := 0
const B_HEIGHT := 1
const B_LIVES := 2
const B_CHARGE := 3
const B_CURSE := 4
const B_PLACED := 5
const B_FLAGS := 6
## Board flags.
const BF_OUT := 1
const BF_FINISHED := 2
const BF_HOLD := 4
const BF_IMMUNE := 8
## Reject reasons.
const R_FINISH := 1
const R_CURSE := 2

class Rec:
	var id := 0
	var name := ""
	var color := 0
	var color_pref := -1
	var bot := false
	var guest := false
	var wins := 0
	var in_round := false
	var placed := 0
	var clean_seen := {}
	var charge := 0
	var curse := -1
	var falls := 0
	var lives_lost := 0
	var collapse_at := -100.0
	var standing := 0
	var height := 0.0
	var best := 0.0
	var above_since := -1.0
	var heard := false
	var out := false
	var out_at := -1.0
	var finished := false
	var finish_t := 0.0
	var place := 0
	var hexes_sent := 0
	var hexes_got := 0
	var hexed_at := -100.0
	var immune_until := -100.0

var game: Node
var players := {}  # id -> Rec
var phase := Phase.WARMUP
var left := WARMUP
var setup := {}
var build_t := 0.0
var _board_in := 0.0
var _match_over := false
var _first_finish := -1.0
var _rejects := 0
var _rng := RandomNumberGenerator.new()
var _finish_order := 0

func _init(g: Node) -> void:
	game = g
	_rng.randomize()
	StackConfig.ensure()
	var first_seed := StackConfig.seed_value if StackConfig.seed_value != 0 else _rng.randi_range(1, 1 << 30)
	setup = {"cycle": StackConfig.mode, "mode": StackConfig.round_mode(StackConfig.mode, 1), "seed": first_seed,
		"round": 1, "match": 1, "wins": StackConfig.wins, "finish": FINISH, "hexes": StackConfig.hexes}
	left = _warmup_time()

func _warmup_time() -> float:
	if StackConfig.warmup >= 0.0:
		return StackConfig.warmup
	return WARMUP_SOLO if Net.members.is_empty() else WARMUP

static func now() -> float:
	return Net.now()

# --- Players --------------------------------------------------------------------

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
	while have < StackConfig.bot_count() and players.size() < MAX_PLAYERS:
		var id := Net.free_bot_id()
		Net.add_bot(id)
		_join(id, _free_bot_name(), true)
		have += 1
	while have > StackConfig.bot_count():
		for r: Rec in players.values():
			if r.bot:
				remove_player(r.id)
				Net.remove_bot(r.id)
				break
		have -= 1

func _free_bot_name() -> String:
	var used := {}
	for r: Rec in players.values():
		used[r.name] = true
	var start := _rng.randi_range(0, StackBot.NAMES.size() - 1)
	for i in range(StackBot.NAMES.size()):
		var n := StackBot.bot_name(start + i)
		if not used.has(n):
			return n
	return StackBot.bot_name(start) + " II"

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
	print("[stack-host] %s%s joined (%d players)" % [pname, " (bot)" if bot else "", players.size()])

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
	return {"game": "stack", "setup": setup, "phase": phase, "left": left, "roster": roster, "you": id}

func remove_player(id: int) -> void:
	if players.erase(id):
		Net.broadcast([Proto.LEFT, id])
		_check_round_end()

func _on_hello(from: int, pname: String) -> void:
	if players.has(from):
		return
	if players.size() >= MAX_PLAYERS:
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
		Proto.S_STATE: _on_state(rec, int(msg[1]), msg[2], int(msg[4]))
		Proto.S_PLACED:
			if _counting(rec) and int(msg[1]) == rec.placed:
				rec.placed += 1
		Proto.S_CLEAN: _on_clean(rec, int(msg[1]))
		Proto.S_FALL:
			if _counting(rec):
				_note_falls(rec, clampi(int(msg[1]), 0, rec.placed))
		Proto.S_CURSE: _on_curse(rec, int(msg[1]))
		Proto.S_FINISH: _on_finish(rec)
		Proto.S_LOOK:
			rec.color_pref = clampi(int(msg[1]), -1, 7)
			_assign_color(rec)
			Net.broadcast([Proto.S_COLOR, rec.id, rec.color])

func _counting(rec: Rec) -> bool:
	return phase == Phase.BUILD and rec.in_round and not rec.out and not rec.finished

func _on_state(rec: Rec, seq: int, rows: PackedFloat32Array, flags: int) -> void:
	if rows.size() % StackPieces.ROW != 0 or rows.size() > StackPieces.ROW * 400:
		return
	rec.heard = true
	# Relay first: rivals draw it whatever the phase.
	Net.broadcast([Proto.S_TOWER, rec.id, seq, rows, flags], false, rec.id)
	if not _counting(rec):
		if phase != Phase.BUILD:
			rec.height = StackPieces.tower_height(rows)
		return
	rec.height = StackPieces.tower_height(rows)
	rec.best = maxf(rec.best, rec.height)
	rec.standing = StackPieces.settled_count(rows)
	# Pieces let go that are not on the tower any more were lost (allow the
	# newest one or two to be in flight between the reports).
	_note_falls(rec, rec.placed - rec.standing - 1)
	if str(setup.mode) == "race" and rec.height >= float(setup.finish) - HEIGHT_TOL:
		if rec.above_since < 0.0:
			rec.above_since = build_t
	else:
		rec.above_since = -1.0

## Blocks lost so far (claimed, or missing from the tower). A loss more than
## COLLAPSE after the one before starts a new collapse, which costs a life.
func _note_falls(rec: Rec, n: int) -> void:
	if n <= rec.falls:
		return
	rec.falls = n
	if build_t - rec.collapse_at > StackTower.COLLAPSE:
		rec.lives_lost += 1
	rec.collapse_at = build_t
	_check_lives(rec)

func _check_lives(rec: Rec) -> void:
	if str(setup.mode) != "survival" or rec.out:
		return
	if rec.lives_lost >= StackTower.LIVES:
		rec.out = true
		rec.out_at = build_t
		Net.broadcast([Proto.S_OUT, rec.id])
		print("[stack-host] %s is out (%d placed, %.1f m)" % [rec.name, rec.placed, rec.best])
		_send_board()
		_check_round_end()

func _on_clean(rec: Rec, n: int) -> void:
	if not _counting(rec) or not bool(setup.hexes) or n < 0 or n >= rec.placed or rec.clean_seen.has(n):
		return
	rec.clean_seen[n] = true
	if rec.curse >= 0:
		return
	rec.charge += 1
	if rec.charge >= StackCurses.PIPS:
		rec.charge = 0
		rec.curse = _rng.randi_range(0, StackCurses.COUNT - 1)
	_send_board()

func _on_curse(rec: Rec, target: int) -> void:
	if rec.curse < 0 or not _counting(rec):
		_rejects += 1
		Net.send_to(rec.id, [Proto.S_REJECT, rec.id, R_CURSE])
		return
	var kind := rec.curse
	if StackCurses.is_self(kind):
		rec.curse = -1
		rec.hexes_sent += 1
		if kind == StackCurses.CLEANSE:
			rec.immune_until = maxf(rec.immune_until, build_t + HEX_IMMUNITY)
		print("[stack-hex] %.1f s %s self %s" % [build_t, rec.name, StackCurses.name_of(kind)])
		Net.broadcast([Proto.S_CURSED, rec.id, rec.id, kind])
		_send_board()
		return
	var to: Rec = players.get(target)
	if to == null or to == rec or not to.in_round or to.out or to.finished:
		_rejects += 1
		Net.send_to(rec.id, [Proto.S_REJECT, rec.id, R_CURSE])
		return
	# Someone hexed a moment ago gets a breather: the hex goes to the next
	# non-immune leader instead, if there is one.
	if build_t < to.immune_until or build_t - to.hexed_at < HEX_BREATHER:
		var alt := _next_target(rec, to)
		if alt != null:
			to = alt
	if build_t < to.immune_until:
		_rejects += 1
		Net.send_to(rec.id, [Proto.S_REJECT, rec.id, R_CURSE])
		return
	to.hexed_at = build_t
	to.immune_until = build_t + HEX_IMMUNITY
	rec.curse = -1
	rec.hexes_sent += 1
	to.hexes_got += 1
	print("[stack-hex] %.1f s %s -> %s %s" % [build_t, rec.name, to.name, StackCurses.name_of(kind)])
	Net.broadcast([Proto.S_CURSED, rec.id, to.id, kind])
	_send_board()

func _next_target(from: Rec, not_this: Rec) -> Rec:
	var best: Rec = null
	for r: Rec in players.values():
		if r == from or r == not_this or not r.in_round or r.out or r.finished or build_t < r.immune_until or build_t - r.hexed_at < HEX_BREATHER:
			continue
		var sc := r.height + (100.0 * (StackTower.LIVES - r.lives_lost) if str(setup.mode) == "survival" else 0.0)
		var bsc := -INF if best == null else best.height + (100.0 * (StackTower.LIVES - best.lives_lost) if str(setup.mode) == "survival" else 0.0)
		if sc > bsc:
			best = r
	return best

func _on_finish(rec: Rec) -> void:
	if not _counting(rec) or str(setup.mode) != "race":
		return
	var ok := rec.height >= float(setup.finish) - HEIGHT_TOL and rec.above_since >= 0.0 \
		and build_t - rec.above_since >= HOLD_SEEN
	if not ok:
		_rejects += 1
		print("[stack-host] %s: finish refused (%.2f m, over the line %.1f s)" % [rec.name, rec.height, build_t - rec.above_since if rec.above_since >= 0.0 else 0.0])
		Net.send_to(rec.id, [Proto.S_REJECT, rec.id, R_FINISH])
		return
	rec.finished = true
	rec.finish_t = build_t
	_finish_order += 1
	rec.place = _finish_order
	Net.broadcast([Proto.S_FINISHED, rec.id, rec.place, build_t])
	print("[stack-host] %s holds the ribbon at %.1f s (%.1f m, %d pieces)" % [rec.name, build_t, rec.height, rec.placed])
	if _first_finish < 0.0:
		_first_finish = build_t
		left = minf(left, FINISH_GRACE)
		_send_flow()
	_send_board()

# --- Flow ------------------------------------------------------------------------------

func tick(dt: float) -> void:
	left -= dt
	if phase == Phase.BUILD:
		build_t += dt
	_board_in -= dt
	if _board_in <= 0.0:
		_board_in = BOARD_INTERVAL
		_send_board()
	match phase:
		Phase.WARMUP:
			if left <= 0.0:
				_start_countdown()
		Phase.COUNTDOWN:
			if left <= 0.0:
				_go()
		Phase.BUILD:
			if left <= 0.0:
				_end_round()
		Phase.RESULTS:
			if left <= 0.0:
				_next_round()

func _send_board() -> void:
	var rows: Array = []
	for r: Rec in players.values():
		var f := (BF_OUT if r.out else 0) | (BF_FINISHED if r.finished else 0) | (BF_HOLD if r.above_since >= 0.0 else 0) | (BF_IMMUNE if build_t < r.immune_until else 0)
		rows.append([r.id, r.height, StackTower.LIVES - mini(r.lives_lost, StackTower.LIVES), r.charge, r.curse, r.placed, f])
	Net.broadcast([Proto.S_BOARD, rows], false)

func _send_flow() -> void:
	Net.broadcast([Proto.S_FLOW, int(phase), left])

func skip_warmup() -> void:
	if phase == Phase.WARMUP:
		left = 0.0

func skip_results() -> void:
	if phase == Phase.RESULTS:
		left = 0.0

func _start_countdown() -> void:
	phase = Phase.COUNTDOWN
	left = COUNTDOWN
	build_t = 0.0
	_first_finish = -1.0
	_finish_order = 0
	for r: Rec in players.values():
		r.in_round = true
		r.placed = 0
		r.clean_seen.clear()
		r.charge = OPENING_CHARGE if bool(setup.get("hexes", true)) else 0
		r.curse = -1
		r.falls = 0
		r.lives_lost = 0
		r.collapse_at = -100.0
		r.standing = 0
		r.height = 0.0
		r.best = 0.0
		r.above_since = -1.0
		r.out = false
		r.out_at = -1.0
		r.finished = false
		r.finish_t = 0.0
		r.place = 0
		r.hexes_sent = 0
		r.hexes_got = 0
		r.hexed_at = -100.0
		r.immune_until = -100.0
	Net.broadcast([Proto.S_SETUP, setup.duplicate()])
	_send_flow()
	_send_board()

func _go() -> void:
	phase = Phase.BUILD
	left = RACE_LIMIT if str(setup.mode) == "race" else SURVIVAL_LIMIT
	build_t = 0.0
	_send_flow()

func _alive() -> int:
	var n := 0
	for r: Rec in players.values():
		if r.in_round and not r.out:
			n += 1
	return n

func _in_round() -> int:
	var n := 0
	for r: Rec in players.values():
		if r.in_round:
			n += 1
	return n

func _check_round_end() -> void:
	if phase != Phase.BUILD:
		return
	if str(setup.mode) == "survival":
		var alive := _alive()
		if alive == 0 or (alive <= 1 and _in_round() >= 2):
			left = minf(left, 1.2)
	else:
		var all_done := true
		for r: Rec in players.values():
			if r.in_round and not r.finished:
				all_done = false
		if all_done:
			left = minf(left, 1.0)

func ranked() -> Array:
	var rs: Array = players.values()
	var surv := str(setup.mode) == "survival"
	rs.sort_custom(func(a: Rec, b: Rec) -> bool:
		if a.in_round != b.in_round:
			return a.in_round
		if surv:
			if a.out != b.out:
				return not a.out
			if a.out and b.out and a.out_at != b.out_at:
				return a.out_at > b.out_at
			if a.lives_lost != b.lives_lost:
				return a.lives_lost < b.lives_lost
			return a.best > b.best
		if a.finished != b.finished:
			return a.finished
		if a.finished:
			return a.place < b.place
		return a.height > b.height)
	return rs

func _end_round() -> void:
	phase = Phase.RESULTS
	var rows: Array = []
	var rk := ranked()
	_match_over = false
	if not rk.is_empty() and (rk[0] as Rec).in_round:
		(rk[0] as Rec).wins += 1
	for i in range(rk.size()):
		var r: Rec = rk[i]
		r.place = i + 1
		rows.append([r.id, r.name, r.color, r.place, r.best if str(setup.mode) == "survival" else r.height, StackTower.LIVES - mini(r.lives_lost, StackTower.LIVES),
			r.placed, r.wins, r.finished, r.out, r.hexes_sent, r.in_round])
		if r.wins >= int(setup.wins):
			_match_over = true
	left = MATCH_RESULTS if _match_over else RESULTS
	Net.broadcast([Proto.S_RESULTS, rows, _match_over])
	_send_flow()
	if not rk.is_empty():
		var w: Rec = rk[0]
		print("[stack-host] round %d (%s): %s wins with %.1f m, %d pieces%s" % [int(setup.round), str(setup.mode), w.name,
			w.best if str(setup.mode) == "survival" else w.height, w.placed, " — match over" if _match_over else ""])
		# One line per round for balance runs: length, and per player place,
		# blocks, losses and hexes sent/got.
		var parts: Array = []
		for r: Rec in rk:
			parts.append("%s p%d %db %df %d/%dh" % [r.name, r.place, r.placed, r.falls, r.hexes_sent, r.hexes_got])
		print("[stack-round] %d %s %.0fs: %s" % [int(setup.round), str(setup.mode), build_t, ", ".join(parts)])

func _next_round() -> void:
	if _match_over:
		for r: Rec in players.values():
			r.wins = 0
		setup.match = int(setup.match) + 1
		setup.round = 1
	else:
		setup.round = int(setup.round) + 1
	setup.mode = StackConfig.round_mode(str(setup.cycle), int(setup.round))
	setup.seed = _rng.randi_range(1, 1 << 30)
	_start_countdown()

func summary() -> String:
	var parts: Array = []
	for r: Rec in ranked():
		parts.append("%s %dW %.1fm %dp %df%s" % [r.name, r.wins, r.height, r.placed, r.falls, " out" if r.out else ""])
	return "round %d, match %d, %s, %s, rejects %d: %s" % [int(setup.round), int(setup.match), str(setup.mode),
		Phase.keys()[phase], _rejects, ", ".join(parts)]
