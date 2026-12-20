extends Node
## The human model (run by tests/artillery_human_test.gd). It plays the
## local cannon through real InputEventKey events (or a pad: stick and
## trigger through Game.test_pad, the A button as real
## InputEventJoypadButton events), at human reaction times, and it only uses
## what the screen shows a player: where the cannons are, the wind gauge's
## number, the HUD's angle and power readouts and the cross that marks where
## its last shot went off. Its plan is the usual one: pick an elevation, guess
## a power for the distance and the wind, then correct the power from where
## the last shot landed (raising the barrel when a hill is in the way).
##
## Switches: --human=keys|pad, --human-matches=<n>, --human-speed=<time
## scale>, --human-seed=<n>. Prints `[arc-human]` lines and quits.

const Game := preload("res://scripts/artillery/artillery.gd")

var mode := "keys"
## pro: knows the key speed-up and plans each hold (open loop). new: a
## newcomer who holds a key while watching the readout and lets go a
## reaction time after it reaches the number, then taps to fix it up.
var hands := "pro"
## Closed-loop hold: [angle?, target, up?, release countdown (-1: watching)].
var _watching: Array = []
var _last_dir := {}
var matches := 2
var speed := 3.0
var rng := RandomNumberGenerator.new()

## This person's habits (fixed for the run): how much power they think a
## unit of miss is worth, and how they read the wind.
var _gain := 1.0
var _wind_k := 0.9

var _g: Node
var _turn_seen := -1
var _round_seen := -1
var _phase_seen := -1
var _step := ""
var _wait := 0.0
var _hold := 0.0
var _held: Array = []  # keys (or pad axes) held down now
var _want := [45.0, 60.0]
var _want_shell := 0
var _turn_t := 0.0
## Per target seat this round: the last shot [angle, power, wind toward, cross or null].
var _memory := {}
var _cross_before = null
var _fire_target := -1
var _hp_before := 0
var _shot_no := 0
var _results_pressed := false

var _game_t := 0.0
var _round_t0 := -1.0
var _match_t0 := 0.0
var _round_lens: Array = []
var _round_turns: Array = []
var _match_lens: Array = []
var stats := {"overshoots": 0, "shots": 0, "hits": 0, "rounds_won": 0, "rounds_lost": 0, "matches": 0, "match_wins": 0,
	"timeouts": 0, "aim_time": 0.0, "presses": 0}
var hits_by_shot := [0, 0, 0, 0, 0, 0]
var tries_by_shot := [0, 0, 0, 0, 0, 0]
var first_hit: Array = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var seed_v := 4242
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		if a.begins_with("--human="):
			mode = v
		elif a.begins_with("--human-matches="):
			matches = maxi(1, v.to_int())
		elif a.begins_with("--human-speed="):
			speed = clampf(v.to_float(), 1.0, 8.0)
		elif a.begins_with("--human-hands="):
			hands = v
		elif a == "--human-old-aim":
			# The round-2 curve: no tap step, a fast speed-up.
			Game.AIM_TAP = 0.0
			Game.AIM_HOLD_DELAY = 0.0
			Game.AIM_RAMP = 0.95
			Game.AIM_ANGLE_RATE = Vector2(22.0, 85.0)
			Game.AIM_POWER_RATE = Vector2(16.0, 55.0)
		elif a.begins_with("--human-seed="):
			seed_v = v.to_int()
	rng.seed = seed_v
	_gain = clampf(rng.randfn(1.0, 0.25), 0.6, 1.5)
	_wind_k = clampf(rng.randfn(0.9, 0.3), 0.3, 1.6)
	Engine.time_scale = speed
	print("[arc-human] %s player, gain %.2f, wind sense %.2f, x%.1f time" % [mode, _gain, _wind_k, speed])

func _process(delta: float) -> void:
	_g = get_tree().current_scene
	if _g == null or not ("server" in _g) or _g.server == null or _g.view == null:
		return
	var dt := delta  # already scaled by Engine.time_scale: game seconds
	_game_t += dt
	_watch_flow()
	if int(_g.phase) == ArcServer.Phase.RESULTS:
		_release_all()
		return
	var mine: bool = _g.my_turn() and int(_g.phase) == ArcServer.Phase.AIM and (_g._shot as Dictionary).is_empty()
	if not mine:
		if _step != "":
			_release_all()
			if _step != "fired":
				stats.timeouts += 1
				print("[arc-human] turn ran out in step %s (want %s, aim %s)" % [_step, str(_want), str(_g.aim())])
			_step = ""
		return
	if int(_g.turn) != _turn_seen:
		_turn_seen = int(_g.turn)
		_plan()
		_step = "think"
		_last_dir.clear()
		_wait = maxf(0.6, rng.randfn(1.5, 0.45))
		_turn_t = 0.0
	_turn_t += dt
	_drive(dt)

# --- Seeing the game ----------------------------------------------------------------

func _me() -> ArcSim.Cannon:
	return _g.view.sim.cannon(int(_g.active))

func _target() -> ArcSim.Cannon:
	var me := _me()
	var best: ArcSim.Cannon = null
	for c in _g.view.sim.cannons:
		if c.seat != me.seat and c.alive and (best == null or absf(c.x - me.x) < absf(best.x - me.x)):
			best = c
	return best

func _watch_flow() -> void:
	var ph := int(_g.phase)
	if ph == _phase_seen:
		if ph == ArcServer.Phase.RESULTS and not _results_pressed and float(_g.phase_left) < 11.0:
			_results_pressed = true
			if int(stats.matches) >= matches:
				_finish()
			else:
				_tap_key(KEY_ENTER)
		return
	_phase_seen = ph
	if ph == ArcServer.Phase.ROUND_OVER:
		var won: bool = int(_g.server.last_winner) == Net.local_id
		stats.rounds_won += 1 if won else 0
		stats.rounds_lost += 0 if won else 1
		var rl := _game_t - _round_t0 if _round_t0 >= 0.0 else 0.0
		_round_lens.append(rl)
		_round_turns.append(int(_g.server.turn_in_round))
		print("[arc-human] round %d %s after %d turns, %.0f s (host so far: %s)" % [int(_g.round), "WON" if won else "lost", int(_g.server.turn_in_round), rl, _g.server.summary()])
	elif ph == ArcServer.Phase.RESULTS:
		stats.matches += 1
		_match_lens.append(_game_t - _match_t0)
		var mine: ArcServer.Rec = _g.server.players.get(Net.local_id)
		if mine != null and mine.wins >= int(_g.server.need):
			stats.match_wins += 1
		_results_pressed = false
	elif ph == ArcServer.Phase.INTRO:
		_round_t0 = _game_t
		if int(_g.round) == 1:
			_match_t0 = _game_t
		if int(_g.round) != _round_seen:
			_round_seen = int(_g.round)
			_memory.clear()
			_shot_no = 0

# --- The plan -------------------------------------------------------------------------

func _plan() -> void:
	var me := _me()
	var t := _target()
	if me == null or t == null:
		_want = [float(_g.aim()[0]), float(_g.aim()[1])]
		return
	var dir := 1.0 if t.x > me.x else -1.0
	var d := absf(t.x - me.x)
	var rise := me.y - t.y  # target higher: positive
	var wind_toward := float(roundi(float(_g.wind))) * dir
	var elev := 50.0
	var power := 0.0
	var mem: Array = _memory.get(t.seat, [])
	var cross = _g.view.last_hit.get(me.seat)
	_want_shell = 0
	if mem.is_empty():
		if rise > 160.0:
			elev = 60.0
		power = 42.0 + d / 1920.0 * 52.0 + rise * 0.025 + rng.randfn(0.0, 7.0) - wind_toward * _wind_k
	else:
		elev = float(mem[0])
		power = float(mem[1])
		if cross == null or (mem[3] != null and cross == mem[3]):
			# No cross moved: it flew off the screen, far too long.
			power -= 9.0 + rng.randf_range(0.0, 4.0)
		else:
			var c: Vector2 = cross
			var miss := (c.x - t.x) * dir  # + long, - short
			var from_me := (c.x - me.x) * dir
			if from_me < d * 0.5 and c.y < t.y + 40.0:
				# It hit the hill between us: lob it higher.
				elev = minf(elev + 12.0, 78.0)
				power += 4.0
			else:
				power -= miss * power / (2.0 * maxf(d, 200.0)) * _gain * rng.randfn(1.0, 0.18)
				# Close now: time for the good stuff (an auger first, then scatter).
				if absf(miss) < 80.0:
					for k in [ArcSim.Shell.DIGGER, ArcSim.Shell.CLUSTER, ArcSim.Shell.BOUNCER]:
						if me.ammo[k] > 0:
							_want_shell = k
							break
		power -= (wind_toward - float(mem[2])) * _wind_k * rng.randfn(1.0, 0.3)
	power = clampf(power, 15.0, 100.0)
	var ang := elev if dir > 0.0 else 180.0 - elev
	_want = [ang, power]
	_memory[t.seat] = [elev, power, wind_toward, cross]
	_fire_target = t.seat

# --- Hands ---------------------------------------------------------------------------

func _drive(dt: float) -> void:
	if not _watching.is_empty():
		var a0: Array = _g.aim()
		var now := float(a0[0]) if bool(_watching[0]) else float(a0[1])
		var left := (float(_watching[1]) - now) * (1.0 if bool(_watching[2]) else -1.0)
		if float(_watching[3]) < 0.0:
			if left <= 0.5:
				_watching[3] = maxf(0.12, rng.randfn(0.25, 0.05))  # see it, let go
		else:
			_watching[3] = float(_watching[3]) - dt
			if float(_watching[3]) <= 0.0:
				_watching = []
				_release_all()
				_wait = maxf(0.15, rng.randfn(0.3, 0.06))
		return
	if _hold > 0.0:
		_hold -= dt
		if _hold <= 0.0:
			_release_all()
			_wait = maxf(0.15, rng.randfn(0.28, 0.06))  # look at the readout again
		return
	if _wait > 0.0:
		_wait -= dt
		return
	# Out of time: a person rushes the shot.
	var rush: bool = float(_g.turn_left) < 2.5
	var a: Array = _g.aim()
	match _step:
		"think":
			_step = "angle"
		"angle":
			var da := float(_want[0]) - roundf(float(a[0]))
			if absf(da) < 0.6 or rush:
				_step = "power"
			else:
				# Up the readout: A (keys) or stick left (the barrel swings that way).
				_press(da > 0.0, absf(da), true)
		"power":
			var dp := float(_want[1]) - roundf(float(a[1]))
			if absf(dp) < 0.6 or rush:
				_step = "shell"
			else:
				_press(dp > 0.0, absf(dp), false)
		"shell":
			if int(a[2]) == _want_shell or rush:
				_step = "fire"
				_wait = maxf(0.12, rng.randfn(0.3, 0.08))
			else:
				if mode == "pad":
					_tap_pad(JOY_BUTTON_RIGHT_SHOULDER)
				else:
					_tap_key([KEY_1, KEY_2, KEY_3, KEY_4][_want_shell])
				stats.presses += 1
				_wait = maxf(0.2, rng.randfn(0.35, 0.08))
		"fire":
			var me := _me()
			var t: ArcSim.Cannon = _g.server.sim.cannon(_fire_target)
			_hp_before = t.hp if t != null else 0
			_cross_before = _g.view.last_hit.get(me.seat)
			if mode == "pad":
				_tap_pad(JOY_BUTTON_A)
			else:
				_tap_key(KEY_SPACE)
			stats.shots += 1
			stats.aim_time += _turn_t
			_step = "fired"
			_wait = 0.05
			get_tree().create_timer(1.0).timeout.connect(_check_hit)

## Holds the control that moves the angle (or the power) up or down by
## `amount` readout units: a long press, or a fine (Shift / LT) one when close.
func _press(up: bool, amount: float, angle: bool) -> void:
	var dkey := "a" if angle else "p"
	if _last_dir.has(dkey) and bool(_last_dir[dkey]) != up:
		stats.overshoots += 1
	_last_dir[dkey] = up
	if hands == "new":
		_press_newcomer(up, amount, angle)
		return
	var fine := amount <= 5.0
	var rate := 7.0 if angle else 6.0
	var t := 0.0
	if fine:
		t = amount / rate * rng.randfn(1.0, 0.2)
	else:
		# A long hold speeds up (the game's ramp); a person has a feel for
		# it, aims a little short and keeps each hold under a second.
		t = _hold_for(maxf(amount - 2.0, 1.0), angle) * rng.randfn(1.0, 0.15)
	_hold = clampf(t, 0.06, 1.0)
	stats.presses += 1
	if mode == "pad":
		var pad := {"lt": 1.0 if fine else 0.0}
		if angle:
			pad["lx"] = -0.95 if up else 0.95
		else:
			pad["ly"] = -0.95 if up else 0.95
		Game.test_pad = pad
		_held = ["pad"]
	else:
		var key: Key
		if angle:
			key = KEY_A if up else KEY_D
		else:
			key = KEY_W if up else KEY_S
		_held = [key]
		if fine:
			_held.push_front(KEY_SHIFT)
		for k: Key in _held:
			_key(k, true)

## A newcomer: taps when close, else holds and watches (no fine modifier).
func _press_newcomer(up: bool, amount: float, angle: bool) -> void:
	stats.presses += 1
	var target := float(_want[0] if angle else _want[1])
	if amount <= 6.0:
		_hold = maxf(0.06, rng.randfn(0.09, 0.02))  # a tap
	else:
		_watching = [angle, target, up, -1.0]
	if mode == "pad":
		var pad := {}
		pad["lx" if angle else "ly"] = (-0.95 if up else 0.95) * (0.5 if amount <= 6.0 else 1.0)
		Game.test_pad = pad
		_held = ["pad"]
	else:
		var key: Key = (KEY_A if up else KEY_D) if angle else (KEY_W if up else KEY_S)
		_held = [key]
		_key(key, true)

## How long to hold for `amount` with the game's own curve (a tap's step,
## a pause, then a gentle speed-up: Game.AIM_*).
func _hold_for(amount: float, angle: bool) -> float:
	var rates: Vector2 = Game.AIM_ANGLE_RATE if angle else Game.AIM_POWER_RATE
	var moved := Game.AIM_TAP
	var t := 0.0
	var dt := 1.0 / 60.0
	while moved < amount and t < 3.0:
		moved += Game._aim_rate(t, rates, 0.0, false) * dt
		t += dt
	return t

func _release_all() -> void:
	_watching = []
	for k in _held:
		if k is String:
			Game.test_pad = {}
		else:
			_key(k, false)
	_held.clear()
	_hold = 0.0

func _key(k: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = down
	Input.parse_input_event(e)

func _tap_key(k: Key) -> void:
	_key(k, true)
	_key.call_deferred(k, false)

func _tap_pad(b: JoyButton) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.pressed = down
		Input.parse_input_event(e)

func _check_hit() -> void:
	var t: ArcSim.Cannon = _g.server.sim.cannon(_fire_target)
	var hit := t != null and t.hp < _hp_before
	var k := mini(_shot_no, hits_by_shot.size() - 1)
	tries_by_shot[k] += 1
	if hit:
		hits_by_shot[k] += 1
		stats.hits += 1
		if not _memory.has("hit"):
			_memory["hit"] = true
			first_hit.append(_shot_no + 1)
	_shot_no += 1

func _finish() -> void:
	var rates: Array = []
	for k in range(hits_by_shot.size()):
		rates.append("%d%%" % int(round(100.0 * hits_by_shot[k] / maxf(1.0, tries_by_shot[k]))))
	var fh := 0.0
	for v: int in first_hit:
		fh += v
	print("[arc-human] %s: matches %d (won %d), rounds won %d lost %d, shots %d, hits %d (%d%%), hit rate by shot in a round %s, first hit on shot %.1f, aim %.1f s a turn, %.1f presses a turn, %.1f overshoots a turn, timeouts %d" % [
		mode, stats.matches, stats.match_wins, stats.rounds_won, stats.rounds_lost, stats.shots, stats.hits,
		int(round(100.0 * stats.hits / maxf(1.0, stats.shots))), ", ".join(rates), fh / maxf(1.0, first_hit.size()),
		stats.aim_time / maxf(1.0, stats.shots), float(stats.presses) / maxf(1.0, stats.shots), float(stats.overshoots) / maxf(1.0, stats.shots), stats.timeouts])
	print("[arc-human] pace: %s" % pace())
	print("[arc-human] host: %s" % _g.server.summary())
	print("[arc-human] table: %s" % str(_g.results))
	Engine.time_scale = 1.0
	get_tree().quit(0)

## Rounds: average turns and game-seconds (intro to round over); matches: game-seconds.
func pace() -> String:
	var t := 0.0
	var n := 0
	for v: float in _round_lens:
		t += v
	for v: int in _round_turns:
		n += v
	var m := 0.0
	for v: float in _match_lens:
		m += v
	var k := maxf(1.0, _round_lens.size())
	return "%d rounds, %.1f turns and %.0f s a round (longest %d turns); %d matches, %.0f s a match" % [
		_round_lens.size(), n / k, t / k, (_round_turns.max() if not _round_turns.is_empty() else 0), _match_lens.size(), m / maxf(1.0, _match_lens.size())]
