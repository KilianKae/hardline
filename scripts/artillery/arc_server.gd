class_name ArcServer
extends RefCounted
## The Arcline host's authority (lives on the host's scene). Owns the roster,
## the terrain and the turns: WARMUP (people join) -> INTRO (a fresh
## landscape, cannons land) -> AIM (one cannon's turn, on a timer) -> FLIGHT
## (everyone replays the shot record) -> AIM ... until one cannon is left ->
## ROUND_OVER -> the next round, until someone has the round wins to take
## the match -> RESULTS -> a new match.
##
## Remote players report their aim (A_AIM) and fire (A_FIRE); the host's own
## player and its pass-the-pad guests are read from this machine's input by
## the scene (`local_aim`, `local_fire`); bots think here. Only the player
## whose turn it is may aim or fire, once per turn, with ammo it has.

enum Phase { WARMUP, INTRO, AIM, FLIGHT, ROUND_OVER, RESULTS }

const WARMUP_TIME := 8.0
## Alone with bots there is nobody to wait for (friends can still drop in
## mid-round: they take over a bot).
const WARMUP_SOLO := 0.5
const JOIN_EXTEND := 6.0
const INTRO_TIME := 2.2
## After the last event of a shot, before the next turn.
const AFTER_SHOT := 0.9
const ROUND_OVER_TIME := 4.0
const RESULTS_TIME := 14.0
const FLOW_INTERVAL := 1.0
const AIM_INTERVAL := 1.0 / 15.0
## Pass-the-pad: extra seconds when the pad changes hands.
const PASS_TIME := 3.0
const ACTIVE_ALL := -2
const MAX_CANNONS := 8
const BOT_NAMES := ["Mortimer", "Howitz", "Bertha", "Petard", "Culver", "Falconet", "Basilisk", "Saker",
	"Bombard", "Minion", "Drake", "Robinet"]
const STYLE_NAMES := ["Ochre Downs", "Red Mesa", "Frost Valley", "Twin Peaks"]

class Rec:
	var id := 0
	var name := ""
	var bot := false
	var local := false
	var color := -1
	var color_pref := -1
	var seat := -1
	var wins := 0
	var kills := 0
	var damage := 0
	var seq := -1

var game: Node
var sim := ArcSim.new()
var players := {}
var seat_ids: Array[int] = []
var ai := {}  # seat -> ArcBot
var phase := Phase.WARMUP
var left := WARMUP_TIME
var round := 0
var match_no := 1
var need := 3
var timer := 20.0
var simultaneous := false
var turn := 0
var active := -1
var _locked := {}
var last_winner := 0
var style := 0
var _style_base := -1
var _rounds_started := 0
## Seat whose next turn is the match's opening near miss (-1: none).
var _opener := -1
var round_seed := 0
## seat -> [angle, power, shell] of the turn in progress.
var aims := {}
var _fired := false
var _order: Array = []
var _first_seat := 0
var _prev_local := -1
var _aim_in := 0.0
var _flow_in := 0.0
var _rng := RandomNumberGenerator.new()
var stats := {"rounds": 0, "matches": 0, "shots": 0, "kills": 0, "timeouts": 0, "rejected": 0, "falls": 0, "sunk": 0, "rerolls": 0, "openers": 0, "flood_ends": 0}

func _init(g: Node) -> void:
	game = g
	_rng.randomize()
	need = ArcConfig.wins
	timer = float(ArcConfig.timer)
	simultaneous = ArcConfig.simultaneous and ArcConfig.hotseat <= 1
	if ArcConfig.warmup >= 0.0:
		left = ArcConfig.warmup

static func now() -> float:
	return Net.now()

# --- Roster ------------------------------------------------------------------------------

func handle(from: int, msg: Array) -> void:
	match int(msg[0]):
		Proto.HELLO: _on_hello(from, str(msg[2]))
		Proto.A_AIM: _on_aim(from, msg)
		Proto.A_FIRE: _on_fire(from, msg)
		Proto.A_LOOK: _on_look(from, int(msg[1]))

## The host's own player and its pass-the-pad guests (ids, P1 first).
func add_local(id: int, pname: String, guest_names := PackedStringArray()) -> Array:
	var ids: Array = [id]
	_join(id, pname, false, true, Settings.color_pref)
	for i in range(guest_names.size()):
		var gid := Net.free_bot_id()
		Net.add_bot(gid)
		_join(gid, guest_names[i], false, true, -1)
		ids.append(gid)
	fill_bots()
	_send_setup()
	return ids

func humans() -> int:
	var n := 0
	for r: Rec in players.values():
		if not r.bot:
			n += 1
	return n

func _on_hello(from: int, pname: String) -> void:
	if players.has(from):
		return
	if humans() >= MAX_CANNONS:
		Net.refuse(from, "Every cannon is taken")
		return
	Net.accept(from)
	var rec := _join(from, Settings.clean_name(pname), false, false, -1)
	if phase == Phase.WARMUP:
		left = maxf(left, JOIN_EXTEND)
		fill_bots()
	elif phase in [Phase.INTRO, Phase.AIM, Phase.FLIGHT]:
		# A bot hands over its cannon at once (alive ones first).
		var pick: Rec = null
		for r: Rec in players.values():
			if r.bot and r.seat >= 0 and (pick == null or (_alive(r.seat) and not _alive(pick.seat))):
				pick = r
		if pick != null:
			var seat := pick.seat
			_remove(pick.id)
			_take_seat(rec, seat)
			if seat == active and phase == Phase.AIM:
				left = maxf(left, 10.0)
				_send_turn()
	_send_setup()
	_send_flow()

func _alive(seat: int) -> bool:
	var c := sim.cannon(seat)
	return c != null and c.alive

func _join(id: int, pname: String, bot: bool, local: bool, color_pref: int) -> Rec:
	var rec := Rec.new()
	rec.id = id
	rec.name = pname
	rec.bot = bot
	rec.local = local
	rec.color_pref = color_pref
	players[id] = rec
	_assign_color(rec)
	if not bot and not local:
		Net.send_to(id, [Proto.WELCOME, id, Proto.PROTOCOL, _full_state(id)])
	print("[arc-host] %s%s joined (%d players)" % [pname, " (bot)" if bot else "", players.size()])
	return rec

func _full_state(id: int) -> Dictionary:
	var st := {"game": "artillery", "setup": setup(), "phase": phase, "left": left, "you": id}
	if round > 0 and phase != Phase.WARMUP:
		st["round"] = round_info()
		st["turn"] = [turn, active, sim.wind, left]
	return st

func remove_player(id: int) -> void:
	var rec: Rec = players.get(id)
	if rec == null:
		return
	var seat := rec.seat
	_remove(id)
	# A bot takes over the leaver's cannon until the round ends.
	if seat >= 0 and phase in [Phase.INTRO, Phase.AIM, Phase.FLIGHT, Phase.ROUND_OVER]:
		var b := _add_bot()
		_take_seat(b, seat)
		if seat == active and phase == Phase.AIM and not _fired:
			(ai[seat] as ArcBot).begin(sim)
	elif phase == Phase.WARMUP:
		fill_bots()
	_send_setup()

func _remove(id: int) -> void:
	var rec: Rec = players.get(id)
	if rec == null:
		return
	players.erase(id)
	if rec.seat >= 0 and rec.seat < seat_ids.size():
		seat_ids[rec.seat] = 0
		ai.erase(rec.seat)
	if rec.bot or rec.local:
		Net.remove_bot(id)
	Net.broadcast([Proto.LEFT, id])

## Exactly ArcConfig.bots bots (never more cannons than MAX_CANNONS, never
## fewer than two).
func fill_bots() -> void:
	var h := humans()
	var want := clampi(ArcConfig.bots, 0, MAX_CANNONS - mini(h, MAX_CANNONS))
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
	return _join(id, _bot_name(), true, false, -1)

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

func rec_at(seat: int) -> Rec:
	if seat < 0 or seat >= seat_ids.size() or seat_ids[seat] == 0:
		return null
	return players.get(seat_ids[seat])

func _take_seat(rec: Rec, seat: int) -> void:
	rec.seat = seat
	seat_ids[seat] = rec.id
	rec.seq = -1
	if rec.bot:
		ai[seat] = ArcBot.new(seat, ArcConfig.bot_skill(), _rng.randi())
	else:
		ai.erase(seat)

func setup() -> Dictionary:
	var roster: Array = []
	for r: Rec in players.values():
		roster.append([r.id, r.name, r.color, r.bot, r.wins, r.seat, r.local])
	return {"round": round, "need": need, "seats": PackedInt64Array(seat_ids), "roster": roster,
		"match": match_no, "last_winner": last_winner, "timer": timer, "simultaneous": simultaneous}

func _send_setup() -> void:
	Net.broadcast([Proto.A_SETUP, setup()])

func _send_flow() -> void:
	_flow_in = FLOW_INTERVAL
	Net.broadcast([Proto.A_FLOW, phase, maxf(left, 0.0)])

func round_info() -> Dictionary:
	return {"round": round, "style": style, "seed": round_seed, "width": sim.width, "tops": sim.top,
		"cannons": sim.cannon_rows(), "props": sim.prop_rows(), "wind": sim.wind, "order": _order, "name": STYLE_NAMES[style % 4], "tide": sim.tide}

# --- Aim and fire --------------------------------------------------------------------------

func _can_act(seat: int) -> bool:
	if phase != Phase.AIM or _fired or seat < 0 or not _alive(seat):
		return false
	if simultaneous and active == ACTIVE_ALL:
		return not _locked.has(seat)
	return seat == active

func _on_aim(from: int, msg: Array) -> void:
	var rec: Rec = players.get(from)
	if rec == null or rec.bot or rec.local or not _can_act(rec.seat):
		return
	var seq := int(msg[1])
	if seq <= rec.seq:
		return
	rec.seq = seq
	aims[rec.seat] = [clampf(float(msg[2]), 0.0, 180.0), clampf(float(msg[3]), 0.0, 100.0), _shell_ok(rec.seat, int(msg[4]))]
	if msg.size() > 5:
		var c := sim.cannon(rec.seat)
		if c != null:
			var want_x := float(msg[5])
			if absf(want_x - c.x) > 0.1:
				sim.move_cannon(rec.seat, want_x - c.x)

func _on_fire(from: int, msg: Array) -> void:
	var rec: Rec = players.get(from)
	if rec == null or rec.bot or rec.local:
		return
	if not _can_act(rec.seat) or int(msg[1]) != turn:
		stats.rejected += 1
		return
	if simultaneous and active == ACTIVE_ALL:
		_lock_shot(rec.seat, float(msg[2]), float(msg[3]), int(msg[4]))
	else:
		fire(active, float(msg[2]), float(msg[3]), int(msg[4]))

func _shell_ok(seat: int, kind: int) -> int:
	var c := sim.cannon(seat)
	if c == null or kind < 0 or kind >= ArcSim.Shell.size() or c.ammo[kind] == 0:
		return ArcSim.Shell.STANDARD
	return kind

## The scene: this machine's player whose turn it is moves its aim.
func local_aim(seat: int, angle: float, power: float, shell: int) -> void:
	if _can_act(seat):
		aims[seat] = [clampf(angle, 0.0, 180.0), clampf(power, 0.0, 100.0), _shell_ok(seat, shell)]

## The scene: this machine's player rolls their cannon along the slope.
func local_move(seat: int, dx: float) -> float:
	if not _can_act(seat):
		return 0.0
	return sim.move_cannon(seat, dx)

func local_fire(seat: int, angle: float, power: float, shell: int) -> void:
	var rec := rec_at(seat)
	if rec != null and rec.local and _can_act(seat):
		if simultaneous and active == ACTIVE_ALL:
			_lock_shot(seat, angle, power, shell)
		else:
			fire(seat, angle, power, shell)

func _lock_shot(seat: int, angle: float, power: float, shell: int) -> void:
	if _fired or _locked.has(seat) or not _alive(seat):
		return
	_locked[seat] = [clampf(angle, 0.0, 180.0), clampf(power, 0.0, 100.0), _shell_ok(seat, shell)]
	aims[seat] = _locked[seat]
	if _all_locked():
		_fire_volley()

func _all_locked() -> bool:
	for c in sim.cannons:
		if c.alive and not _locked.has(c.seat):
			return false
	return true

func _fire_volley() -> void:
	_fired = true
	var shots: Array = []
	for s: int in _order:
		if not _alive(s):
			continue
		var a: Array = _locked.get(s, aims.get(s, [45.0, 50.0, 0]))
		shots.append([s, float(a[0]), float(a[1]), _shell_ok(s, int(a[2]))])
	var rec := sim.fire_volley(shots)
	if rec.is_empty():
		_next_turn()
		return
	stats.shots += shots.size()
	for e: Array in rec.events:
		match int(e[1]):
			ArcSim.Ev.DAMAGE:
				var by := int(e[3])
				var shooter := rec_at(by)
				if shooter != null and int(e[2]) != by:
					shooter.damage += int(e[5])
			ArcSim.Ev.DEATH:
				stats.kills += 1
				var by := int(e[3])
				var shooter := rec_at(by)
				if shooter != null and int(e[2]) != by:
					shooter.kills += 1
				var gone := rec_at(int(e[2]))
				print("[arc-host] %s knocked out %s on volley %d (×%.2f)" % [shooter.name if shooter != null else "?", gone.name if gone != null else "?", turn, sim.heat])
			ArcSim.Ev.FALL:
				stats.falls += 1
	phase = Phase.FLIGHT
	left = float(rec.duration) + AFTER_SHOT
	Net.broadcast([Proto.A_SHOT, turn, rec])
	_send_flow()

func fire(seat: int, angle: float, power: float, shell: int) -> void:
	_fired = true
	var rec := sim.fire(seat, angle, power, _shell_ok(seat, shell))
	if rec.is_empty():
		_next_turn()
		return
	stats.shots += 1
	var shooter := rec_at(seat)
	if ai.has(seat) and (ai[seat] as ArcBot).opener:
		var tc := sim.cannon((ai[seat] as ArcBot).target_seat)
		var near := INF
		for e: Array in rec.events:
			if int(e[1]) == ArcSim.Ev.BOOM and tc != null:
				near = minf(near, (e[4] as Vector2).distance_to(tc.center()))
		print("[arc-host] opening near miss landed %.0f from the player" % near)
		(ai[seat] as ArcBot).opener = false
	for e: Array in rec.events:
		match int(e[1]):
			ArcSim.Ev.DAMAGE:
				if shooter != null and int(e[2]) != seat:
					shooter.damage += int(e[5])
			ArcSim.Ev.DEATH:
				stats.kills += 1
				if shooter != null and int(e[2]) != seat:
					shooter.kills += 1
				var gone := rec_at(int(e[2]))
				print("[arc-host] %s knocked out %s on turn %d (×%.2f)" % [shooter.name if shooter != null else "?", gone.name if gone != null else "?", turn_in_round, sim.heat])
			ArcSim.Ev.FALL:
				stats.falls += 1
	phase = Phase.FLIGHT
	left = float(rec.duration) + AFTER_SHOT
	Net.broadcast([Proto.A_SHOT, turn, rec])
	_send_flow()

# --- Rounds and turns ----------------------------------------------------------------------

func skip_warmup() -> void:
	if phase == Phase.WARMUP:
		left = 0.0
	elif phase == Phase.RESULTS:
		left = minf(left, 0.0)

func _new_match() -> void:
	round = 0
	last_winner = 0
	for r: Rec in players.values():
		r.wins = 0
		r.kills = 0
		r.damage = 0
	fill_bots()
	_first_seat = 0
	_start_round()

func _start_round() -> void:
	round += 1
	fill_bots()
	# Seats in join order (humans first, this machine's first), up to 8.
	var list: Array = players.values()
	list.sort_custom(func(a: Rec, b: Rec) -> bool:
		if a.bot != b.bot:
			return not a.bot
		if a.local != b.local:
			return a.local
		return a.id < b.id)
	list = list.slice(0, MAX_CANNONS)
	for r: Rec in players.values():
		r.seat = -1
	seat_ids.clear()
	ai.clear()
	seat_ids.resize(list.size())
	for i in range(list.size()):
		_take_seat(list[i], i)
	# The first look differs between launches: the theme order starts at a
	# random one (a fixed --arc-seed keeps it fixed; --arc-style forces it).
	if _style_base < 0:
		_style_base = ArcConfig.style if ArcConfig.style >= 0 else (0 if ArcConfig.seed_v != 0 else randi() % 4)
	# Every round moves on one theme, across rematches too (a rematch used to
	# open on the theme the last round had just used).
	style = (_style_base + _rounds_started) % 4 if ArcConfig.style < 0 else ArcConfig.style
	_rounds_started += 1
	round_seed = ArcConfig.seed_v + round if ArcConfig.seed_v != 0 else _rng.randi()
	var w := 1920.0 if list.size() <= 4 else 2560.0
	var spots: Array = []
	for i in range(list.size()):
		spots.append(i)
	spots.shuffle()
	# Reroll maps whose spawns would be unfair (boxed in, too close).
	for attempt in range(ArcSim.FAIR_TRIES):
		sim = ArcSim.new()
		sim.generate(round_seed + attempt * 7919, style, w)
		sim.place(spots)
		var why := sim.spawn_problem()
		if why == "":
			break
		stats.rerolls += 1
		print("[arc-host] map %d rerolled: %s" % [attempt + 1, why])
	sim.roll_wind(true)
	# Turns go left to right, starting one further along each round.
	_order = []
	var by_x: Array = sim.cannons.duplicate()
	by_x.sort_custom(func(a: ArcSim.Cannon, b: ArcSim.Cannon) -> bool: return a.x < b.x)
	for c: ArcSim.Cannon in by_x:
		_order.append(c.seat)
	_first_seat = _order[(round - 1) % _order.size()]
	_opener = -1
	if round == 1:
		# A match opens with a bot's shot when there is one: the first blast
		# comes sooner, and a newcomer watches one shot before taking theirs.
		for seat: int in _order:
			var r := rec_at(seat)
			if r != null and r.bot:
				_first_seat = seat
				# Alone against bots: that shot lands right next to you.
				if humans() == 1 and ArcConfig.hotseat <= 1 and ArcConfig.opener:
					_opener = seat
				break
	active = -1
	turn_in_round = 0
	_prev_local = -1
	aims.clear()
	phase = Phase.INTRO
	left = INTRO_TIME
	_send_setup()
	Net.broadcast([Proto.A_ROUND, round_info()])
	_send_flow()
	print("[arc-host] round %d of match %d: %d cannons on %s (seed %d)" % [round, match_no, list.size(), STYLE_NAMES[style], round_seed])

var turn_in_round := 0

func _next_turn() -> void:
	if sim.alive_count() <= 1:
		_round_over()
		return
	if turn_in_round >= ArcSim.flood_turns(_order.size()):
		var sunk := sim.rise()
		stats.sunk += sunk.size()
		for s: int in sunk:
			print("[arc-host] the flood took %s" % (rec_at(s).name if rec_at(s) != null else "?"))
		if sim.alive_count() <= 1:
			stats.flood_ends += 1
			_send_turn()
			_round_over()
			return
	if simultaneous:
		if turn_in_round > 0:
			sim.roll_wind()
		active = ACTIVE_ALL
		turn += 1
		turn_in_round += maxi(1, _order.size())
		sim.heat = ArcSim.heat_for(turn_in_round, _order.size())
		_fired = false
		_locked.clear()
		sim.refill_fuel()
		for c in sim.cannons:
			if c.alive:
				aims[c.seat] = [c.angle, c.power, ArcSim.Shell.STANDARD]
				if ai.has(c.seat):
					var bot := ai[c.seat] as ArcBot
					bot.opener = false
					bot.target_seat = -1
					bot.begin(sim)
		left = timer
		phase = Phase.AIM
		_send_turn()
		_send_flow()
		return
	var seat := _first_seat
	if active >= 0:
		var i := _order.find(active)
		for k in range(1, _order.size() + 1):
			var s: int = _order[(i + k) % _order.size()]
			if _alive(s):
				seat = s
				break
	elif not _alive(seat):
		for s: int in _order:
			if _alive(s):
				seat = s
				break
	if active >= 0:
		sim.roll_wind()
	active = seat
	turn += 1
	turn_in_round += 1
	sim.heat = ArcSim.heat_for(turn_in_round, _order.size())
	_fired = false
	sim.refill_fuel(seat)
	var c := sim.cannon(seat)
	aims[seat] = [c.angle, c.power, ArcSim.Shell.STANDARD]
	left = timer
	var rec := rec_at(seat)
	var locals := 0
	for r: Rec in players.values():
		if r.local:
			locals += 1
	if rec != null and rec.local and locals > 1:
		if _prev_local >= 0 and _prev_local != seat:
			left += PASS_TIME
		_prev_local = seat
	phase = Phase.AIM
	if ai.has(seat):
		var bot := ai[seat] as ArcBot
		bot.opener = seat == _opener
		bot.target_seat = -1
		if bot.opener:
			for r: Rec in players.values():
				if not r.bot and r.seat >= 0:
					bot.target_seat = r.seat
			_opener = -1
			stats.openers += 1
		bot.begin(sim)
	_send_turn()
	_send_flow()

func _send_turn() -> void:
	Net.broadcast([Proto.A_TURN, turn, active, sim.wind, left, sim.top, sim.cannon_rows(), sim.tide, sim.prop_rows()])

func _round_over() -> void:
	stats.rounds += 1
	var win_id := 0
	for c in sim.cannons:
		if c.alive:
			var r := rec_at(c.seat)
			if r != null:
				win_id = r.id
	last_winner = win_id
	var w: Rec = players.get(win_id)
	if w != null:
		w.wins += 1
	phase = Phase.ROUND_OVER
	left = ROUND_OVER_TIME
	active = -1
	_send_setup()
	_send_flow()
	print("[arc-host] round %d won by %s after %d turns" % [round, w.name if w != null else "nobody", turn_in_round])

func _champion() -> Rec:
	for r: Rec in players.values():
		if r.wins >= need:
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
		if a.kills != b.kills:
			return a.kills > b.kills
		return a.damage > b.damage)
	var rows: Array = []
	for r: Rec in list:
		rows.append([r.id, r.name, r.color, r.bot, r.wins, r.kills, r.damage])
	# A quick game, you alone against bots: the ladder learns how you did.
	if ArcConfig.quick and humans() == 1 and ArcConfig.hotseat <= 1 and not Party.active():
		var level := SkillLadder.report("artillery", champ.local and not champ.bot)
		print("[arc-host] quick match %s: next quick play has %s" % ["won" if champ.local else "lost", ["easy", "normal", "hard"][level]])
	Net.broadcast([Proto.A_RESULTS, rows])
	phase = Phase.RESULTS
	left = RESULTS_TIME
	match_no += 1
	_send_flow()
	print("[arc-host] match won by %s (%s)" % [champ.name, ", ".join(rows.map(func(r: Array) -> String: return "%s %d" % [r[1], r[4]]))])

# --- Tick ------------------------------------------------------------------------------------

func tick(dt: float) -> void:
	_flow_in -= dt
	if _flow_in <= 0.0:
		_send_flow()
	match phase:
		Phase.WARMUP:
			if humans() <= 1 and ArcConfig.warmup < 0.0:
				left = minf(left, WARMUP_SOLO)
			left -= dt
			if left <= 0.0:
				_new_match()
		Phase.INTRO:
			left -= dt
			if left <= 0.0:
				_next_turn()
		Phase.AIM:
			left -= dt
			if simultaneous and active == ACTIVE_ALL:
				for s: int in ai:
					if not _alive(s) or _locked.has(s) or _fired:
						continue
					var bot: ArcBot = ai[s]
					bot.think(dt)
					aims[s] = [bot.angle, bot.power, bot.shell if bot.ready else ArcSim.Shell.STANDARD]
					if bot.ready:
						_lock_shot(s, bot.angle, bot.power, bot.shell)
						if _fired:
							return
				if left <= 0.0 and not _fired:
					stats.timeouts += 1
					_fire_volley()
				return
			var bot: ArcBot = ai.get(active)
			if bot != null and not _fired:
				bot.think(dt)
				aims[active] = [bot.angle, bot.power, bot.shell if bot.ready else ArcSim.Shell.STANDARD]
				if bot.ready:
					fire(active, bot.angle, bot.power, bot.shell)
					return
			_aim_in -= dt
			if _aim_in <= 0.0 and aims.has(active):
				_aim_in = AIM_INTERVAL
				var a: Array = aims[active]
				var ac := sim.cannon(active)
				var cx := ac.x if ac != null else 0.0
				Net.broadcast([Proto.A_AIMING, active, float(a[0]), float(a[1]), int(a[2]), cx], false)
			if left <= 0.0 and not _fired:
				stats.timeouts += 1
				var a: Array = aims.get(active, [45.0, 50.0, 0])
				fire(active, float(a[0]), float(a[1]), int(a[2]))
		Phase.FLIGHT:
			left -= dt
			if left <= 0.0:
				_next_turn()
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

func summary() -> String:
	return "matches %d rounds %d shots %d kills %d falls %d sunk %d rerolls %d openers %d flood-ended rounds %d timeouts %d rejected %d players %d" % [
		stats.matches, stats.rounds, stats.shots, stats.kills, stats.falls, stats.sunk, stats.rerolls, stats.openers, stats.flood_ends, stats.timeouts, stats.rejected, players.size()]
