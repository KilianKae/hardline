class_name KeepServer
extends RefCounted
## The Keepline host's authority (lives on the host's keep scene). Runs the
## round's KeepSim, seats players in the corners, drives bots, and runs the
## match: WARMUP (wards move, people join) -> COUNTDOWN -> PLAY -> ROUND_OVER
## -> ... until someone has won enough rounds (best of 3 or 5) -> RESULTS ->
## the next match.
##
## Remote players report their own ward 30 times a second (K_STATE); the host
## checks the move against the ward's top speed and uses it. The host's own
## player and its couch guests are read directly from this machine's input;
## bots think here. Snapshots go out 40 times a second, events (bounces,
## bricks, knock-outs) reliably with their host time.

enum Phase { WARMUP, COUNTDOWN, PLAY, ROUND_OVER, RESULTS }

## This match is the menu's QUICK GAME (solo against bots, no party): its
## bots come from SkillLadder, and the match result goes back to it.
static var quick := false

const WARMUP_TIME := 9.0
const WARMUP_SOLO := 1.2
const JOIN_EXTEND := 6.0
const COUNTDOWN_TIME := 4.0
## Alone with bots the 3-2-1 is shorter: nobody to wait for.
const COUNTDOWN_SOLO := 3.0
const ROUND_OVER_TIME := 3.5
const RESULTS_TIME := 11.0
const SNAP_INTERVAL := 1.0 / 40.0
const FLOW_INTERVAL := 1.0
const F_HOLD := 1
## Snapshot seat flags.
const S_ACTIVE := 1
const S_ALIVE := 2
const S_HOLD := 4
const S_WIDE := 8
## A fallen keep whose player's ghost ward still plays.
const S_GHOST := 16
const S_CURVE := 32
const MAX_PLAYERS := 8
const LAYOUTS := {2: [0, 2], 3: [0, 1, 2], 4: [0, 1, 2, 3]}
const BOT_NAMES := ["Flint", "Moss", "Cobble", "Slate", "Basalt", "Quartz", "Ember", "Gravel", "Shale", "Onyx", "Tuff", "Marble"]
## Slack on a reported ward move (network jitter), radians.
const MOVE_SLACK := 0.06
## A remote player's grace (KeepSim.Seat.grace): their round trip plus the
## client's draw delay (keep.gd INTERP) and half a report interval, capped.
const GRACE_BASE := 0.06 + 1.0 / 60.0
const GRACE_MAX := 0.22
const GRACE_EVERY := 0.5

class Rec:
	var id := 0
	var name := ""
	var bot := false
	## On this machine (the host's own player or a couch guest).
	var local := false
	var color := -1
	var color_pref := -1
	var seat := -1
	var wins := 0
	var kos := 0
	var smashed := 0
	var rounds_won_total := 0
	var seq := -1
	var heard := 0.0
	var off := 0.0
	var rejected := 0

var keep: Node
var sim: KeepSim
var players := {}
## seat -> player id (0: empty) for the round being played.
var seat_ids: Array[int] = [0, 0, 0, 0]
## Player ids waiting on deck (5-8 player King-of-the-Court rotation).
var queue: Array[int] = []
var ai := {}  # seat -> KeepBot
var phase := Phase.WARMUP
var left := WARMUP_TIME
var round := 0
var best_of := 3
var powerups := true
var match_no := 1
var last_winner := 0
var _seq := 0
var _snap_in := 0.0
var _flow_in := 0.0
var _rng := RandomNumberGenerator.new()
var _join_order := 0
var _grace_in := 0.0
var stats := {"rounds": 0, "matches": 0, "kos": 0, "bricks": 0, "catches": 0, "powers": 0, "rejected": 0}

func _init(k: Node) -> void:
	keep = k
	_rng.randomize()
	best_of = 5 if Settings.keep_rounds >= 5 else 3
	powerups = Settings.keep_powerups
	sim = KeepSim.new(_rng.randi())
	sim.powerups = powerups
	sim.running = false

static func now() -> float:
	return Net.now()

func need() -> int:
	return floori(best_of / 2.0) + 1

# --- Roster -------------------------------------------------------------------------

func handle(from: int, msg: Array) -> void:
	match int(msg[0]):
		Proto.HELLO: _on_hello(from, str(msg[2]))
		Proto.K_STATE: _on_state(from, msg)
		Proto.K_LOOK: _on_look(from, int(msg[1]))

## The host's own player and its couch guests (returns their ids, P1 first).
func add_local(id: int, pname: String, guest_names := PackedStringArray()) -> Array:
	var ids: Array = [id]
	_join(id, pname, false, true, Settings.color_pref)
	for i in range(guest_names.size()):
		var gid := Net.free_bot_id()
		Net.add_bot(gid)
		_join(gid, guest_names[i], false, true, -1)
		ids.append(gid)
	fill_bots()
	_seat_warmup()
	_send_setup()
	return ids

## Someone played this round and every person's keep has fallen (bots
## still fighting).
func _people_out() -> bool:
	var any := false
	for s: KeepSim.Seat in sim.seats:
		if s.ghost and s.active:
			any = true
			if s.alive:
				return false
	return any and sim.alive_count() >= 2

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
		Net.refuse(from, "Courtyard is full (8 players max)")
		return
	Net.accept(from)
	var rec := _join(from, Settings.clean_name(pname), false, false, -1)
	# A bot hands its keep over at once (mid-round too); otherwise the new
	# player queues for the next round (or takes a free corner in warm-up).
	var bot_seat := -1
	for r: Rec in players.values():
		if r.bot and r.seat >= 0:
			bot_seat = r.seat
	if bot_seat >= 0 and phase != Phase.WARMUP:
		_remove(_rec_at(bot_seat).id)
		_take_seat(rec, bot_seat)
	else:
		fill_bots()
		if phase != Phase.WARMUP and rec.seat < 0 and not queue.has(rec.id):
			queue.append(rec.id)
	if phase == Phase.WARMUP:
		left = maxf(left, JOIN_EXTEND)
		_seat_warmup()
	_send_setup()
	_send_flow()

func _join(id: int, pname: String, bot: bool, local: bool, color_pref: int) -> Rec:
	var rec := Rec.new()
	rec.id = id
	rec.name = pname
	rec.bot = bot
	rec.local = local
	rec.color_pref = color_pref
	rec.heard = now()
	_join_order += 1
	players[id] = rec
	_assign_color(rec)
	if not bot and not local:
		Net.send_to(id, [Proto.WELCOME, id, Proto.PROTOCOL, _full_state(id)])
	print("[keep-host] %s%s joined (%d players)" % [pname, " (bot)" if bot else "", players.size()])
	return rec

func _full_state(id: int) -> Dictionary:
	return {"game": "keep", "setup": setup(), "phase": phase, "left": left, "you": id}

func remove_player(id: int) -> void:
	var rec: Rec = players.get(id)
	if rec == null:
		return
	var seat := rec.seat
	_remove(id)
	# A bot keeps the leaver's keep standing until the round ends.
	if seat >= 0 and phase in [Phase.COUNTDOWN, Phase.PLAY, Phase.ROUND_OVER]:
		var b := _add_bot()
		_take_seat(b, seat)
	elif phase == Phase.WARMUP:
		fill_bots()
		_seat_warmup()
	_send_setup()

func _remove(id: int) -> void:
	var rec: Rec = players.get(id)
	if rec == null:
		return
	players.erase(id)
	queue.erase(id)
	if rec.seat >= 0:
		seat_ids[rec.seat] = 0
		ai.erase(rec.seat)
		sim.seats[rec.seat].remote = false
		sim.seats[rec.seat].grace = 0.0
	if rec.bot or rec.local:
		Net.remove_bot(id)
	Net.broadcast([Proto.LEFT, id])

## Exactly the bots that make up the keeps: Settings.keep_bots of them (3 =
## fill every free corner), never fewer than one opponent.
func fill_bots() -> void:
	var h := humans()
	var want := clampi(Settings.keep_bots, 0, KeepSim.SEATS - 1)
	want = clampi(want, 0, KeepSim.SEATS - h)
	if h + want < 2:
		want = 2 - h
	var bots: Array = []
	for r: Rec in players.values():
		if r.bot:
			bots.append(r)
	while bots.size() > want:
		var b: Rec = bots.pop_back()
		_remove(b.id)
	while bots.size() < want:
		bots.append(_add_bot())

func _add_bot() -> Rec:
	var id := Net.free_bot_id()
	Net.add_bot(id)
	var rec := _join(id, _bot_name(), true, false, -1)
	return rec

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

func _rec_at(seat: int) -> Rec:
	var id := seat_ids[seat]
	return players.get(id) if id != 0 else null

func _take_seat(rec: Rec, seat: int) -> void:
	if rec.seat >= 0 and rec.seat != seat:
		seat_ids[rec.seat] = 0
	rec.seat = seat
	seat_ids[seat] = rec.id
	sim.seats[seat].remote = not rec.bot and not rec.local
	sim.seats[seat].ghost = not rec.bot
	sim.seats[seat].grace = _grace_of(rec) if sim.seats[seat].remote else 0.0
	sim.seats[seat].move = 0.0
	sim.seats[seat].hold = false
	rec.off = sim.seats[seat].off
	rec.seq = -1
	if rec.bot:
		ai[seat] = KeepBot.new(seat, bot_skill(), _rng.randi())
	else:
		ai.erase(seat)

## Corners for everyone, in join order (humans first): opposite corners
## for two, three corners for three; players beyond 4 wait in `queue`.
func _arrange() -> void:
	var list: Array = players.values()
	list.sort_custom(func(a: Rec, b: Rec) -> bool:
		if a.bot != b.bot:
			return not a.bot
		return a.id < b.id if a.local == b.local else a.local)
	var active_list: Array = list.slice(0, KeepSim.SEATS)
	var overflow: Array = list.slice(KeepSim.SEATS)
	var layout: Array = LAYOUTS.get(clampi(active_list.size(), 2, 4), [0, 2])
	for i in range(KeepSim.SEATS):
		seat_ids[i] = 0
	ai.clear()
	queue.clear()
	for r: Rec in players.values():
		r.seat = -1
	for i in range(mini(active_list.size(), layout.size())):
		_take_seat(active_list[i], int(layout[i]))
	for r: Rec in overflow:
		if not r.bot:
			queue.append(r.id)
	for s: KeepSim.Seat in sim.seats:
		if seat_ids[s.index] == 0:
			s.remote = false
			s.grace = 0.0

## King-of-the-Court rotation between rounds for 5-8 players: the round winner
## stays on court; earliest-eliminated players rotate to the back of `queue`
## and queued players step into their freed seats.
func _rotate_queue() -> void:
	# Drop any stale ids from the queue and append unseated humans.
	queue = queue.filter(func(id: int) -> bool:
		var r: Rec = players.get(id)
		return r != null and not r.bot and r.seat < 0)
	for r: Rec in players.values():
		if not r.bot and r.seat < 0 and not queue.has(r.id):
			queue.append(r.id)
	if queue.is_empty():
		return
	# Candidate seats to rotate out: bots first, then earliest-eliminated
	# players (smallest positive out_order), keeping the round winner on court.
	var rot_seats: Array = []
	for i in range(KeepSim.SEATS):
		var r := _rec_at(i)
		if r == null:
			rot_seats.append([i, -1])
		elif r.bot:
			rot_seats.append([i, 0])
		elif i != sim.winner and sim.seats[i].out_order > 0:
			rot_seats.append([i, sim.seats[i].out_order])
	rot_seats.sort_custom(func(a: Array, b: Array) -> bool: return int(a[1]) < int(b[1]))
	var swaps := mini(rot_seats.size(), queue.size())
	var rotated_out: Array[int] = []
	for k in range(swaps):
		var seat_i := int(rot_seats[k][0])
		var outgoing := _rec_at(seat_i)
		var incoming_id: int = queue.pop_front()
		var incoming: Rec = players.get(incoming_id)
		if incoming == null:
			continue
		if outgoing != null:
			if outgoing.bot:
				_remove(outgoing.id)
			else:
				outgoing.seat = -1
				seat_ids[seat_i] = 0
				rotated_out.append(outgoing.id)
		_take_seat(incoming, seat_i)
	for id: int in rotated_out:
		if players.has(id) and not queue.has(id):
			queue.append(id)

## Warm-up: everyone already sits at a keep and can slide the ward.
func _seat_warmup() -> void:
	_arrange()
	var active: Array = []
	for i in range(KeepSim.SEATS):
		if seat_ids[i] != 0:
			active.append(i)
	sim.start_round(active)
	sim.running = false
	sim.balls.clear()

func setup() -> Dictionary:
	var roster: Array = []
	for r: Rec in players.values():
		roster.append([r.id, r.name, r.color, r.bot, r.wins, r.seat])
	return {
		"round": round, "best_of": best_of, "need": need(), "seats": PackedInt64Array(seat_ids),
		"roster": roster, "powerups": powerups, "match": match_no, "last_winner": last_winner,
		"variant": sim.variant, "queue": PackedInt64Array(queue),
	}

func _send_setup() -> void:
	Net.broadcast([Proto.K_SETUP, setup()])

func _send_flow() -> void:
	_flow_in = FLOW_INTERVAL
	Net.broadcast([Proto.K_FLOW, phase, maxf(left, 0.0)])

# --- Ward reports -------------------------------------------------------------------

func _on_state(from: int, msg: Array) -> void:
	var rec: Rec = players.get(from)
	if rec == null or rec.seat < 0 or rec.bot or rec.local:
		return
	var seq := int(msg[1])
	if seq <= rec.seq:
		return
	var t := now()
	var dt := clampf(t - rec.heard, 1.0 / 60.0, 0.5)
	rec.seq = seq
	rec.heard = t
	var s := sim.seats[rec.seat]
	var off := float(msg[2])
	var lim := sim.off_limit(rec.seat)
	# No faster than the ward can slide (with slack for jitter).
	var budget := KeepSim.WARD_SPEED * dt * 1.25 + MOVE_SLACK
	if absf(off - rec.off) > budget:
		rec.rejected += 1
		stats.rejected += 1
		off = rec.off + signf(off - rec.off) * budget
	rec.off = clampf(off, -lim, lim)
	if sim.held_ball(rec.seat) == null:
		s.off = rec.off
	else:
		rec.off = s.off  # the ward stands still while it holds a spark
	s.move = clampf(float(msg[3]), -1.0, 1.0)
	s.hold = int(msg[4]) & F_HOLD != 0

# --- Tick ----------------------------------------------------------------------------

## How long a spark that slipped past this remote player's ward waits for a
## late report (their lag as seen from here).
func _grace_of(rec: Rec) -> float:
	var rtt := -1.0
	if Net.transport != null and Net.transport.has_method("rtt"):
		rtt = float(Net.transport.call("rtt", rec.id))
	if rtt < 0.0:
		rtt = 0.02
	return clampf(rtt + GRACE_BASE, 0.0, GRACE_MAX)

func tick(dt: float) -> void:
	_grace_in -= dt
	if _grace_in <= 0.0:
		_grace_in = GRACE_EVERY
		for r: Rec in players.values():
			if r.seat >= 0 and sim.seats[r.seat].remote:
				sim.seats[r.seat].grace = _grace_of(r)
	for seat: int in ai:
		(ai[seat] as KeepBot).think(sim, dt)
	sim.step(dt)
	for ev: Array in sim.drain_events():
		_count(ev)
		Net.broadcast([Proto.K_EVENT, ev[0], ev[1], ev[2], ev[3], now()])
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
				left = minf(left, WARMUP_SOLO)
			left -= dt
			if left <= 0.0:
				_new_match()
		Phase.COUNTDOWN:
			left -= dt
			if left <= 0.0:
				phase = Phase.PLAY
				sim.running = true
				_send_flow()
		Phase.PLAY:
			if not sim.rush and not sim.over and _people_out():
				sim.rush = true
				print("[keep-host] every person is out at %.1fs: the keeps crumble" % sim.time)
			if sim.over:
				_round_over()
		Phase.ROUND_OVER:
			left -= dt
			if left <= 0.0:
				var champ := _champion()
				if champ != null:
					_results(champ)
				else:
					_start_round()
		Phase.RESULTS:
			left -= dt
			if left <= 0.0:
				_new_match()

func _count(ev: Array) -> void:
	match int(ev[0]):
		KeepSim.Ev.HEART: stats.kos += 1
		KeepSim.Ev.BRICK: stats.bricks += 1
		KeepSim.Ev.CATCH: stats.catches += 1
		KeepSim.Ev.POWER: stats.powers += 1

## Host: the results screen's PLAY AGAIN: the next match now.
func skip_results() -> void:
	if phase == Phase.RESULTS:
		left = 0.0

## Host: start now (warm-up skip from the host's keyboard or pad).
func skip_warmup() -> void:
	if phase == Phase.WARMUP:
		left = 0.0

func _new_match() -> void:
	round = 0
	last_winner = 0
	for r: Rec in players.values():
		r.wins = 0
		r.kos = 0
		r.smashed = 0
	fill_bots()
	_start_round()

func _start_round() -> void:
	round += 1
	if round == 1:
		_arrange()
	else:
		if humans() > KeepSim.SEATS or not queue.is_empty():
			fill_bots()
			_rotate_queue()
		else:
			# Someone waiting for a corner (joined mid-match) gets one now.
			var waiting := false
			for r: Rec in players.values():
				if r.seat < 0 and not r.bot:
					waiting = true
			if waiting:
				fill_bots()
				_arrange()
	var active: Array = []
	for i in range(KeepSim.SEATS):
		if seat_ids[i] != 0:
			active.append(i)
	sim.powerups = powerups
	sim.variant = (match_no + round - 2) % KeepSim.Variant.size()
	sim.first_at = _solo_seat() if quick else -1
	sim.start_round(active)
	for i: int in active:
		var rec: Rec = players.get(seat_ids[i])
		sim.seats[i].ghost = rec != null and not rec.bot
	sim.running = false
	for seat: int in ai:
		ai[seat] = KeepBot.new(seat, bot_skill(), _rng.randi())
	phase = Phase.COUNTDOWN
	left = COUNTDOWN_SOLO if humans() <= 1 else COUNTDOWN_TIME
	_send_setup()
	_send_flow()
	var lag := ""
	for i: int in active:
		if sim.seats[i].grace > 0.0:
			lag += " %d:%.0fms" % [i, sim.seats[i].grace * 1000.0]
	print("[keep-host] round %d of match %d (best of %d): %d keeps%s" % [round, match_no, best_of, active.size(), " (remote ward grace%s)" % lag if lag != "" else ""])

func _round_over() -> void:
	stats.rounds += 1
	var win_id := seat_ids[sim.winner] if sim.winner >= 0 else 0
	last_winner = win_id
	for s: KeepSim.Seat in sim.seats:
		var r := _rec_at(s.index)
		if r != null:
			r.kos += s.kos
			r.smashed += s.smashed
	var w: Rec = players.get(win_id)
	if w != null:
		w.wins += 1
		w.rounds_won_total += 1
	phase = Phase.ROUND_OVER
	left = ROUND_OVER_TIME
	_send_setup()
	_send_flow()
	print("[keep-host] round %d won by %s at %.1fs" % [round, w.name if w != null else "nobody", sim.time])

func _champion() -> Rec:
	for r: Rec in players.values():
		if r.wins >= need():
			return r
	return null

func _results(champ: Rec) -> void:
	stats.matches += 1
	var list: Array = players.values()
	list.sort_custom(func(a: Rec, b: Rec) -> bool:
		if a == champ or b == champ:
			return a == champ
		if a.wins != b.wins:
			return a.wins > b.wins
		if a.kos != b.kos:
			return a.kos > b.kos
		return a.smashed > b.smashed)
	var rows: Array = []
	for r: Rec in list:
		rows.append([r.id, r.name, r.color, r.bot, r.wins, r.kos, r.smashed])
	Net.broadcast([Proto.K_RESULTS, rows])
	phase = Phase.RESULTS
	left = RESULTS_TIME
	match_no += 1
	_send_flow()
	_report_ladder(champ)
	print("[keep-host] match won by %s (%s)" % [champ.name, ", ".join(rows.map(func(r: Array) -> String: return "%s %d" % [r[1], r[4]]))])

## The seat of the one human, when there is exactly one (else -1).
func _solo_seat() -> int:
	var seat := -1
	for r: Rec in players.values():
		if not r.bot:
			if seat >= 0:
				return -1
			seat = r.seat
	return seat

## Bots' skill: the ladder's level in a quick game, else the picked one.
func bot_skill() -> int:
	return SkillLadder.quick_skill("keep") if quick else clampi(Settings.bot_skill, 0, 2)

## A quick game that stayed one local player against bots: tell the ladder
## whether that player won (a LAN friend who joined makes it no ladder game).
func _report_ladder(champ: Rec) -> void:
	if not quick or Party.active():
		return
	var me: Rec = null
	for r: Rec in players.values():
		if r.bot:
			continue
		if not r.local or me != null:
			return
		me = r
	if me == null:
		return
	SkillLadder.report("keep", champ == me)
	print("[keep-host] quick game %s: next quick game on %s" % ["won" if champ == me else "lost", SkillLadder.label("keep").to_lower()])

# --- Snapshot -------------------------------------------------------------------------

## [seats, balls, orb] as the snapshot carries them (the host draws these too).
func view_rows() -> Array:
	var seats: Array = []
	for s: KeepSim.Seat in sim.seats:
		var f := 0
		if s.active:
			f |= S_ACTIVE
		if s.alive:
			f |= S_ALIVE
		if s.hold:
			f |= S_HOLD
		if s.wide > 0.0:
			f |= S_WIDE
		if s.ghost and s.active and not s.alive:
			f |= S_GHOST
		if s.curve > 0.0:
			f |= S_CURVE
		seats.append([s.off, s.bricks, f, sim.ward_mul(s.index), s.aim, s.catch_cd])
	var balls: Array = []
	for b: KeepSim.Ball in sim.balls:
		balls.append([b.id, b.pos, b.vel, b.held_by, b.last, b.wait, b.pierce, b.spin])
	var orb: Array = [sim.orb_kind, sim.orb_pos, sim.orb_left]
	return [seats, balls, orb]

func _send_snapshot() -> void:
	_seq += 1
	var rows := view_rows()
	Net.broadcast([Proto.K_SNAP, _seq, now(), rows[0], rows[1], rows[2], sim.time], false)

## Summary for --quit-after runs.
func summary() -> String:
	var rej := 0
	for r: Rec in players.values():
		rej += r.rejected
	var grace := ""
	for s: KeepSim.Seat in sim.seats:
		if s.grace > 0.0:
			grace += " %d:%.0fms" % [s.index, s.grace * 1000.0]
	return "matches %d rounds %d kos %d bricks %d catches %d powers %d rejected %d players %d saves %d grace%s" % [
		stats.matches, stats.rounds, stats.kos, stats.bricks, stats.catches, stats.powers, rej, players.size(), sim.saves, grace if grace != "" else " none"]
