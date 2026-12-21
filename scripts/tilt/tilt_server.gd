class_name TiltServer
extends RefCounted
## The Tiltline host's authority (lives on the host's tilt scene and, like
## RaceServer, only sees messages: its own player's and its bots' come
## through the Net loopback).
##
## Every player plays their own machine on the same boards (one seed per
## round). Owners simulate their machine and report it 30 times a second;
## the host checks every report (the rod's ends can only move at motor
## speed) and every claim (a sunk target must be the lit one, on the board
## the player is on, where that hole is; the bonus can be no more than the
## host's own clock allows). The host's count of score, balls, star and
## board wins and goes back to everyone (T_SCORE).
##
## JOLTS (players against each other): every star you sink bumps the
## cabinet of the player just ahead of you in the standings (the leader's
## bumps the one just behind), and a board clear bumps everyone. The bumped
## ball is kicked along its rod (TiltSim.jolt). Sent as T_SCORE with
## EV_JOLT: points = the sender's id, negative for a kick to the left. A
## cabinet can be bumped at most once every JOLT_COOLDOWN seconds.
##
## FRENZY: in a round's last FRENZY seconds every star (and its bonus) counts
## double. No message: every peer runs the round clock; the host's count wins.
##
## Phases: WARMUP (practice while people join; Enter on the host starts) ->
## COUNTDOWN -> PLAYING (until everyone is out of balls or the clock runs
## out) -> RESULTS -> COUNTDOWN on a new seed. Joining mid-round: practice
## at your machine until the next one.

enum Phase { WARMUP, COUNTDOWN, PLAYING, RESULTS }
const EV_TARGET := 0
const EV_MISS := 1
const EV_CLEAR := 2
const EV_OVER := 3
const EV_FIX := 4
const EV_JOLT := 5
const EV_HEAVY_JOLT := 6
## Stars sunk in a row without losing a ball to send a heavier tilted jolt.
const STREAK_JOLT := 3
const FRENZY := 30.0
## --tilt-no-frenzy turns it off.
static var frenzy := true
const JOLT_COOLDOWN := 6.0
## Off for a test run that measures the machines alone (--tilt-no-jolts).
static var jolts := true

const WARMUP_TIME := 30.0
const WARMUP_SOLO := 2.0
const JOIN_EXTEND := 10.0
const COUNTDOWN_TIME := 4.0
const RESULTS_TIME := 12.0
const SNAP_INTERVAL := 0.05
const FLOW_INTERVAL := 1.0
## A report may move a rod end this much further than the motor allows (jitter).
const BAR_SLACK := 0.02
const BOT_NAMES := ["Orbit", "Vega", "Lyra", "Comet", "Pulsar", "Nova", "Quasar", "Rigel", "Atlas", "Deneb"]

class Rec:
	var id := 0
	var name := ""
	var bot := false
	var color := 0
	var in_round := false
	var score := 0
	var code := 17
	var balls := TiltSim.BALLS
	var over := false
	var over_at := 0.0
	var target_started := 0.0
	## Seconds the bonus has waited since (balls being returned).
	var held := 0.0
	var bar := Vector2(TiltSim.BAR_MIN, TiltSim.BAR_MIN)
	var ball := Vector2.ZERO
	var ball_state := 0
	var speed := 0.0
	var seq := -1
	var heard := 0.0
	var rejected := 0
	## Until this host time, reports may move the rod anywhere (a machine
	## reset for the round, or a new player).
	var free_until := 0.0
	var targets := 0
	var streak := 0
	var place := 0
	var jolt_until := 0.0
	var jolted := 0

var scene: Node
var players := {}
var phase := Phase.WARMUP
var left := WARMUP_TIME
var round := 0
var seed := 1
## The classic board set (BOARDS in the menu), or fresh boards every round.
var classic := false
## This arcade was opened by QUICK PLAY: its bots follow SkillLadder("tilt")
## and a solo round against them moves the ladder. Custom arcades keep the
## skill picked in SETUP. Reset when the game scene closes.
static var quick := false

## The skill new and returning bots play at on this host.
static func bot_skill() -> int:
	return SkillLadder.quick_skill("tilt") if quick else Settings.tilt_bot_skill
var minutes := 3
var setup := {}
var _seq := 0
var _snap_in := 0.0
var _flow_in := 0.0
var _round_t := 0.0
var _rng := RandomNumberGenerator.new()
var stats := {"rounds": 0, "targets": 0, "misses": 0, "clears": 0, "rejected": 0, "fixes": 0, "clamped": 0, "jolts": 0, "frenzy": 0}

func _init(s: Node) -> void:
	scene = s
	_rng.randomize()
	minutes = clampi(Settings.tilt_minutes, 1, 10)
	classic = boards_classic()
	seed = _pick_seed()
	setup = _make_setup()

static func now() -> float:
	return Net.now()

## The setup every peer builds the round from: the board seed and the
## generator version (TiltBoard.GEN fresh boards, 1 for the classic set).
func _make_setup() -> Dictionary:
	return {"seed": seed, "round": round, "minutes": minutes, "gen": 1 if classic else TiltBoard.GEN}

## Fresh boards: a new seed every round (--tilt-seed fixes the first one).
## Classic: always the same.
func _pick_seed() -> int:
	if classic:
		return TiltBoard.CLASSIC_SEED
	if round <= 1 and Settings.tilt_seed != 0:
		return Settings.tilt_seed
	# Board 1 looks different from the last two games' (ROUND4: variety on
	# first look; most players see board 1 only. Audit 4: avoiding only the
	# last one, and never in automated runs, gave 2 styles in 5 launches).
	var recent := _recent_first_styles()
	var s := _rng.randi_range(1, 999999)
	for _try in range(40):
		if not recent.has(TiltBoard.first_style(s)):
			break
		s = _rng.randi_range(1, 999999)
	var st := TiltBoard.first_style(s)
	print("[tilt-board1] round %d opens on %s (recent: %s)" % [maxi(1, round), TiltBoard.NAMES[st], ", ".join(recent.map(func(x: int) -> String: return TiltBoard.NAMES[x]))])
	recent.push_front(st)
	_save_first_styles(recent.slice(0, RECENT_FIRST))
	return s

## How many past board-1 styles a new one avoids (of the 4 that open).
const RECENT_FIRST := 2

## Automated runs keep their own list, so the rule runs (and is logged)
## there too without touching the player's.
static func _first_file() -> String:
	return "user://tilt_boards_auto.cfg" if Settings.automated() else BOARDS_FILE

func _recent_first_styles() -> Array:
	var cfg := ConfigFile.new()
	if cfg.load(_first_file()) != OK:
		return []
	var out: Array = []
	for x in cfg.get_value("tilt", "recent_first_styles", []):
		out.append(int(x))
	var old := int(cfg.get_value("tilt", "last_first_style", -1))
	if out.is_empty() and old >= 0:
		out.append(old)
	return out.slice(0, RECENT_FIRST)

func _save_first_styles(list: Array) -> void:
	var cfg := ConfigFile.new()
	cfg.load(_first_file())
	cfg.set_value("tilt", "recent_first_styles", list)
	cfg.save(_first_file())

## The round's last FRENZY seconds: stars count double.
func in_frenzy() -> bool:
	return frenzy and phase == Phase.PLAYING and left <= FRENZY

func gen() -> int:
	return int(setup.get("gen", TiltBoard.GEN))

func board(board_seed: int, number: int) -> TiltBoard:
	return TiltBoard.make(board_seed, number, gen())

## BOARDS in the menu: fresh generated boards (default) or the classic set.
## Kept in Tiltline's own file; --tilt-classic picks classic for one run.
const BOARDS_FILE := "user://tilt_boards.cfg"

static func boards_classic() -> bool:
	if "--tilt-classic" in OS.get_cmdline_user_args():
		return true
	var cfg := ConfigFile.new()
	if cfg.load(BOARDS_FILE) != OK:
		return false
	return bool(cfg.get_value("tilt", "classic", false))

static func set_boards_classic(on: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(BOARDS_FILE)
	cfg.set_value("tilt", "classic", on)
	cfg.save(BOARDS_FILE)

# --- Roster --------------------------------------------------------------------------

func handle(from: int, msg: Array) -> void:
	match int(msg[0]):
		Proto.HELLO: _on_hello(from, str(msg[2]))
		Proto.T_STATE: _on_state(from, msg)
		Proto.T_EVENT: _on_event(from, int(msg[1]), int(msg[2]), int(msg[3]), msg[4])

func add_local(id: int, pname: String) -> void:
	_join(id, pname, false)
	fill_bots()

func _on_hello(from: int, pname: String) -> void:
	if Net.is_bot(from):
		_remove_bot(from)
	if players.has(from):
		return
	if players.size() >= Net.MAX_PLAYERS:
		_remove_bot(_spare_bot())
		_check_round_end()
	if players.size() >= Net.MAX_PLAYERS:
		Net.refuse(from, "The arcade is full")
		return
	Net.accept(from)
	_join(from, Settings.clean_name(pname), false)
	fill_bots()
	if phase == Phase.WARMUP:
		left = maxf(left, JOIN_EXTEND)
		_send_flow()

func _join(id: int, pname: String, bot: bool) -> void:
	var rec := Rec.new()
	rec.id = id
	rec.name = pname
	rec.bot = bot
	rec.heard = now()
	rec.color = _free_color(id)
	# Joining during the countdown is joining the round: it has not begun.
	rec.in_round = phase == Phase.COUNTDOWN
	rec.target_started = now()
	rec.free_until = now() + 2.0
	players[id] = rec
	if not bot:
		Net.send_to(id, [Proto.WELCOME, id, Proto.PROTOCOL, _full_state(id)])
	Net.broadcast([Proto.JOINED, id, rec.name, rec.color, bot], true, id)
	print("[tilt-host] %s%s joined (%d players)" % [pname, " (bot)" if bot else "", players.size()])

func _free_color(id: int) -> int:
	var used := {}
	for r: Rec in players.values():
		used[r.color] = true
	if id == Net.local_id and Settings.color_pref >= 0 and not used.has(Settings.color_pref):
		return Settings.color_pref
	for c in range(8):
		if not used.has(c):
			return c
	return players.size() % 8

func _full_state(id: int) -> Dictionary:
	var roster: Array = []
	for r: Rec in players.values():
		roster.append([r.id, r.name, r.color, r.bot, r.in_round, r.score, r.code, r.balls])
	return {"game": "tilt", "setup": setup, "phase": phase, "left": left, "roster": roster, "you": id}

func remove_player(id: int) -> void:
	if players.erase(id):
		Net.broadcast([Proto.LEFT, id])
		fill_bots()
		_check_round_end()

func fill_bots() -> void:
	var humans := 0
	var bots := 0
	for r: Rec in players.values():
		if r.bot:
			bots += 1
		else:
			humans += 1
	var want := clampi(Settings.tilt_bots, 0, maxi(0, Net.MAX_PLAYERS - humans))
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

## The bot a newcomer takes the place of: one out of balls, or sitting the
## round out, before one still playing.
func _spare_bot() -> int:
	for r: Rec in players.values():
		if r.bot and (r.over or not r.in_round):
			return r.id
	return _last_bot()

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

# --- Reports and claims ----------------------------------------------------------------

func _on_state(from: int, msg: Array) -> void:
	var rec: Rec = players.get(from)
	if rec == null:
		return
	var seq := int(msg[1])
	if seq <= rec.seq:
		return
	var bar: Vector2 = msg[2]
	var t := now()
	var dt := clampf(t - rec.heard, 0.0, 1.0) if rec.seq >= 0 else 1.0
	rec.heard = t
	rec.seq = seq
	var budget := TiltSim.MOTOR_SPEED * dt * 1.3 + BAR_SLACK
	var inside := bar.x >= TiltSim.BAR_MIN - 0.001 and bar.x <= TiltSim.BAR_MAX + 0.001 \
		and bar.y >= TiltSim.BAR_MIN - 0.001 and bar.y <= TiltSim.BAR_MAX + 0.001 \
		and absf(bar.x - bar.y) <= TiltSim.MAX_DIFF + 0.002
	if not inside:
		rec.rejected += 1
		stats.rejected += 1
		return
	# Faster than the motors: counted (the claims are what score; the rod is
	# only drawn), and drawn from where it is now.
	if t > rec.free_until and (absf(bar.x - rec.bar.x) > budget or absf(bar.y - rec.bar.y) > budget):
		rec.rejected += 1
		stats.rejected += 1
	rec.bar = bar
	var b: Vector2 = msg[3]
	rec.ball = Vector2(clampf(b.x, 0.0, TiltSim.W), clampf(b.y, -0.1, TiltSim.H))
	rec.ball_state = clampi(int(msg[4]), 0, TiltSim.Ball.OVER)
	rec.speed = clampf(float(msg[6]), -2.0, 2.0)

func _on_event(from: int, kind: int, code: int, bonus: int, at: Vector2) -> void:
	var rec: Rec = players.get(from)
	if rec == null:
		return
	if phase != Phase.PLAYING or not rec.in_round or rec.over:
		return
	if code != rec.code:
		_fix(rec)
		return
	var bn := rec.code / 16
	var t := rec.code % 16
	var b := board(seed, bn)
	if kind == 0:
		# The lit target, where that hole is, with no more bonus than our clock allows.
		if at.distance_to(b.target_pos(t)) > TiltSim.HOLE_R * 1.5:
			rec.rejected += 1
			stats.rejected += 1
			_fix(rec)
			return
		# Slack: the machine's clock is physics time, which a slow frame can
		# fall behind wall time by a little; claims inside it are honest.
		var since := now() - rec.target_started
		var ran := since - rec.held - 1.0 - 0.12 * since
		var allowed := maxf(TiltSim.BONUS_FLOOR, TiltSim.bonus_start(t) - TiltSim.BONUS_DRAIN * maxf(0.0, ran))
		var got := int(clampf(float(bonus), TiltSim.BONUS_FLOOR, allowed))
		if got < bonus:
			stats.clamped += 1
		var pts := TiltSim.star_points(t, bn) + got
		if in_frenzy():
			pts *= 2
			stats.frenzy += 1
		rec.score += pts
		rec.targets += 1
		rec.streak += 1
		stats.targets += 1
		if rec.targets == 1:
			print("[tilt-host] %s's first star %.1f s into round %d" % [rec.name, now() - _round_t, round])
		var ev := EV_TARGET
		t += 1
		if t > TiltBoard.TARGETS:
			rec.score += TiltSim.CLEAR_BONUS
			rec.balls = mini(rec.balls + 1, TiltSim.MAX_BALLS)
			bn += 1
			t = 1
			ev = EV_CLEAR
			stats.clears += 1
		rec.code = bn * 16 + t
		rec.target_started = now()
		rec.held = TiltSim.hold_time(at)
		Net.broadcast([Proto.T_SCORE, rec.id, rec.score, rec.code, rec.balls, ev, pts])
		var heavy := rec.streak > 0 and rec.streak % STREAK_JOLT == 0
		_jolt_from(rec, ev == EV_CLEAR, heavy)
	else:
		rec.streak = 0
		rec.balls -= 1
		rec.held += TiltSim.hold_time(at)
		stats.misses += 1
		var ev2 := EV_MISS
		if rec.balls <= 0:
			rec.balls = 0
			rec.over = true
			rec.over_at = now()
			ev2 = EV_OVER
		Net.broadcast([Proto.T_SCORE, rec.id, rec.score, rec.code, rec.balls, ev2, 0])
		_check_round_end()

## Who rec's star bumps: the player just ahead (just behind for the leader),
## or, for a board clear, everyone else still playing. A 3-star streak sends
## a heavier tilted jolt (EV_HEAVY_JOLT).
func _jolt_from(rec: Rec, everyone: bool, heavy := false) -> void:
	if not jolts:
		return
	var order: Array = []
	for r: Rec in ranked():
		if not r.over:
			order.append(r)
	var i := order.find(rec)
	if i < 0 or order.size() < 2:
		return
	var victims: Array = []
	if everyone:
		victims = order.filter(func(r: Rec) -> bool: return r != rec)
	else:
		victims.append(order[i - 1] if i > 0 else order[1])
	var t := now()
	var ev := EV_HEAVY_JOLT if heavy else EV_JOLT
	for v: Rec in victims:
		if t < v.jolt_until:
			continue
		v.jolt_until = t + JOLT_COOLDOWN
		if heavy:
			v.free_until = maxf(v.free_until, t + 0.35)
		v.jolted += 1
		stats.jolts += 1
		var from := rec.id if _rng.randi_range(0, 1) == 1 else -rec.id
		print("[tilt-jolt] %s -> %s%s%s at %.1f s" % [rec.name, v.name, " (clear)" if everyone else "", " (streak)" if heavy else "", t - _round_t])
		Net.broadcast([Proto.T_SCORE, v.id, v.score, v.code, v.balls, ev, from])

## The owner's machine disagrees with ours: tell it what we counted.
func _fix(rec: Rec) -> void:
	stats.fixes += 1
	Net.send_to(rec.id, [Proto.T_SCORE, rec.id, rec.score, rec.code, rec.balls, EV_FIX, 0])

# --- Phases ----------------------------------------------------------------------------

func tick(dt: float) -> void:
	left -= dt
	match phase:
		Phase.WARMUP:
			if _humans() <= 1 and left > WARMUP_SOLO and not Settings.automated():
				left = WARMUP_SOLO
				_send_flow()
			if left <= 0.0:
				_start_countdown()
		Phase.COUNTDOWN:
			if left <= 0.0:
				_go()
		Phase.PLAYING:
			if left <= 0.0:
				_end_round()
		Phase.RESULTS:
			if left <= 0.0:
				_next_round()
	_snap_in -= dt
	if _snap_in <= 0.0:
		_snap_in = SNAP_INTERVAL
		_send_snapshot()
	_flow_in -= dt
	if _flow_in <= 0.0:
		_flow_in = FLOW_INTERVAL
		_send_flow()

func _humans() -> int:
	var n := 0
	for r: Rec in players.values():
		if not r.bot:
			n += 1
	return n

## Enter on the host: start now (warm-up or results).
func skip_wait() -> void:
	if phase == Phase.WARMUP or phase == Phase.RESULTS:
		left = 0.0

func _send_flow() -> void:
	Net.broadcast([Proto.T_FLOW, phase, maxf(0.0, left)], false)

func _start_countdown() -> void:
	round += 1
	if round > 1:
		seed = _pick_seed()
	setup = _make_setup()
	Lan.tilt_round = round
	for r: Rec in players.values():
		r.in_round = true
		r.score = 0
		r.code = 17
		r.balls = TiltSim.BALLS
		r.over = false
		r.targets = 0
		r.streak = 0
		r.place = 0
		r.jolt_until = 0.0
		r.jolted = 0
		r.free_until = now() + 1.5
	Net.broadcast([Proto.T_SETUP, setup])
	phase = Phase.COUNTDOWN
	left = COUNTDOWN_TIME
	_send_flow()
	print("[tilt-host] round %d on seed %d gen %d (%d players, %d min) board1 %s" % [round, seed, gen(), players.size(), minutes, board(seed, 1).geo_hex()])

func _go() -> void:
	phase = Phase.PLAYING
	left = minutes * 60.0
	var t := now()
	_round_t = t
	for r: Rec in players.values():
		r.target_started = t
		r.held = 0.0
	stats.rounds += 1
	_send_flow()

func _check_round_end() -> void:
	if phase != Phase.PLAYING:
		return
	var any := false
	for r: Rec in players.values():
		if r.in_round and not r.over:
			any = true
	if not any:
		_end_round()

func ranked() -> Array:
	var rows: Array = []
	for r: Rec in players.values():
		if r.in_round:
			rows.append(r)
	rows.sort_custom(func(a: Rec, b: Rec) -> bool:
		if a.score != b.score:
			return a.score > b.score
		if a.code != b.code:
			return a.code > b.code
		return a.id < b.id)
	return rows

func _end_round() -> void:
	if phase != Phase.PLAYING:
		return
	phase = Phase.RESULTS
	left = RESULTS_TIME
	var rows: Array = []
	var place := 1
	for r: Rec in ranked():
		r.place = place
		rows.append([r.id, r.name, r.score, r.code, r.color])
		place += 1
	Net.broadcast([Proto.T_RESULTS, rows])
	_send_flow()
	var line := PackedStringArray()
	for row: Array in rows:
		line.append("%s=%d" % [row[1], row[2]])
	print("[tilt-host] round %d over: %s" % [round, ", ".join(line)])

func _next_round() -> void:
	_start_countdown()

func _send_snapshot() -> void:
	_seq += 1
	var rows: Array = []
	for r: Rec in players.values():
		rows.append([r.id, r.bar, r.ball, r.ball_state, r.code, r.balls, r.score, r.speed])
	Net.broadcast([Proto.T_SNAP, _seq, now(), rows, maxf(0.0, left) if phase == Phase.PLAYING else 0.0], false)

func summary() -> String:
	return "rounds=%d targets=%d misses=%d clears=%d rejected=%d fixes=%d clamped=%d jolts=%d frenzy_stars=%d players=%d" % [
		stats.rounds, stats.targets, stats.misses, stats.clears, stats.rejected, stats.fixes, stats.clamped, stats.jolts, stats.frenzy, players.size()]
