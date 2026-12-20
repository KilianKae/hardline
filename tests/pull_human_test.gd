extends SceneTree
const DT := 1.0 / PullTower.PHYSICS_HZ
## Timberline with a modelled person at the table, headless:
##   $GODOT --headless --fixed-fps 240 --path . -s res://tests/pull_human_test.gd -- [--hand=keys|stick|mouse|all] [--rounds=n]
## The person plays only through input events (key presses, a stick's
## axis, mouse button and motion), fed to PullInput the way the scene does,
## with a reaction time and no x-ray eyes: they look for the gap above a
## short block (reading it worse than a normal bot), poke a block and watch
## the GRIP and SWAY meters and the layer above, as the How to Play says. They sit at a table with one easy,
## one normal and one hard bot. Prints, per hand, how many turns they
## finished, how long a turn took, and who toppled the towers. Exit code 1
## if the person can't finish turns or loses more than half the rounds
## (over all the hands played: run --hand=all).

const REACT := 0.25
## How well the person reads a gap (units of noise; bots: 0.045 / 0.03 / 0.012).
const EYE := 0.04

var failures: Array[String] = []
var tower: PullTower
var turn: PullTurn
var input: PullInput
var rounds := 6
var hands: Array = ["keys", "stick", "mouse"]
var rng := RandomNumberGenerator.new()
var _lost_all := 0
var _rounds_all := 0

func _initialize() -> void:
	Engine.physics_ticks_per_second = PullTower.PHYSICS_HZ
	Input.use_accumulated_input = false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--rounds="):
			rounds = a.substr(9).to_int()
		elif a.begins_with("--hand="):
			var h := a.substr(7)
			if h != "all":
				hands = [h]
	var root := Node3D.new()
	get_root().add_child(root)
	tower = PullTower.new()
	root.add_child(tower)
	_run.call_deferred()

func check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		print("[pull-human] FAIL: ", what)

func _run() -> void:
	for hand: String in hands:
		await _table(hand)
	# A fair share at 4 seats is a quarter of the rounds. A person who can't
	# read the gaps (this one doesn't look) may lose more, but not most: over
	# every hand played (6 rounds of one hand is too few to judge).
	print("[pull-human] the person lost %d of %d rounds" % [_lost_all, _rounds_all])
	check(_lost_all * 2 <= _rounds_all, "the person loses at most half the rounds (%d of %d)" % [_lost_all, _rounds_all])
	if failures.is_empty():
		print("[pull-human] all passed")
	preload("res://tests/test_quit.gd").now(self, 0 if failures.is_empty() else 1)

# --- Events -----------------------------------------------------------------------

func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	input.handle_event(e)

func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = down
	_send(e)

func _axis(v: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = 0
	e.axis = JOY_AXIS_LEFT_Y
	e.axis_value = v
	_send(e)

func _button(down: bool, at: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	_send(e)

func _motion(at: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	_send(e)

# --- The table ----------------------------------------------------------------------

func _table(hand: String) -> void:
	rng.seed = hash(hand)
	var lost := {"human": 0, 0: 0, 1: 0, 2: 0}
	var times: Array = []
	var finished := 0
	var timeouts := 0
	var lasted: Array = []
	var bot_timeouts := 0
	for r in range(rounds):
		tower.set_dynamic(false)
		tower.build(7000 + r * 13, 15)
		tower.set_dynamic(true)
		for i in range(600):
			await physics_frame
		var state := tower.state()
		var seats: Array = ["human", 0, 1, 2]
		for k in range(r % 4):
			seats.push_back(seats.pop_front())
		var bots := {}
		for k in range(seats.size()):
			if seats[k] is int:
				bots[k] = PullBot.new(int(seats[k]), r * 7 + k)
		var turns := 0
		while turns < 70:
			var seat: int = turns % seats.size()
			input = PullInput.new()
			input.tower = tower
			turn = PullTurn.new(tower)
			turn.begin(state, PullTurn.limit_for(35.0, turns, seats.size()), turns % 4)
			var res: Dictionary
			if seats[seat] is String:
				res = await _human_turn(hand)
				if not res.lost:
					finished += 1
					times.append(res.t)
				if res.timeout:
					timeouts += 1
			else:
				res = await _bot_turn(bots[seat])
				if res.get("timeout", false):
					bot_timeouts += 1
			if res.lost:
				lost[seats[seat]] += 1
				break
			state = tower.state()
			turns += 1
		lasted.append(turns)
	var mean_t := 0.0
	for t: float in times:
		mean_t += t
	mean_t /= maxf(1, times.size())
	print("[pull-human] %s: %d clean turns (mean %.1f s, %d timeouts); topples: person %d, easy %d, normal %d, hard %d; towers lasted %s; bot time-outs %d" % [
		hand, finished, mean_t, timeouts, lost.human, lost[0], lost[1], lost[2], str(lasted), bot_timeouts])
	check(finished >= rounds * 2, "%s: the person finishes turns (%d)" % [hand, finished])
	check(mean_t < 30.0, "%s: a turn takes a person under 30 s (%.1f)" % [hand, mean_t])
	_lost_all += int(lost.human)
	_rounds_all += rounds

func _bot_turn(bot: PullBot) -> Dictionary:
	bot._tried.clear()
	bot._phase = "think"
	var t := 0.0
	while true:
		turn.step(DT, bot.intent(turn, DT))
		await physics_frame
		t += DT
		if turn.stage == PullTurn.Stage.DONE:
			return {"lost": false, "t": t}
		if turn.stage == PullTurn.Stage.FALLING:
			return {"lost": true, "t": t}
		if turn.timed_out and turn.stage < PullTurn.Stage.SETTLE and t > turn.limit + 1.5:
			return {"lost": true, "t": t, "timeout": true}
	return {}

# --- The person ---------------------------------------------------------------------

## What the person sees, REACT s late: [t, grip, sway, layer above moving, pulled].
var _seen: Array = []
var _grab_state := PackedFloat32Array()
var _t := 0.0

func _look() -> Dictionary:
	if tower.held >= 0 and _grab_state.is_empty():
		_grab_state = tower.state()
	var now := {"t": _t, "grip": tower.strain, "sway": clampf(PullTower.shift(_grab_state if _grab_state.size() > 0 else turn.start, tower.state(), turn.sel if turn.taken < 0 else turn.taken) / PullTower.SWAY_FULL, 0.0, 1.0),
		"drag": _drag(), "s": absf(tower.pull_s)}
	_seen.append(now)
	while _seen.size() > 1 and float(_seen[1].t) <= _t - REACT:
		_seen.pop_front()
	return _seen[0]

## The layer above the held block moving along with it (you can see that).
func _drag() -> float:
	if turn.sel < 0 or _grab_state.size() != tower.count() * PullTower.STRIDE or tower.held < 0:
		return 0.0
	var y := PullTower.pos_of(_grab_state, turn.sel).y
	var m := 0.0
	var now := tower.state()
	for j in range(tower.count()):
		var p0 := PullTower.pos_of(_grab_state, j)
		if j != turn.sel and p0.y - y > 0.5 and p0.y - y < 1.6:
			m = maxf(m, absf((PullTower.pos_of(now, j) - p0).dot(tower.axis)))
	return m

## Steps the turn for `secs` with what the hands hold now.
func _wait(secs: float) -> void:
	var t := 0.0
	while t < secs and turn.stage != PullTurn.Stage.DONE and turn.stage != PullTurn.Stage.FALLING:
		turn.step(DT, input.intent(turn, DT))
		await physics_frame
		t += DT
		_t += DT
		_look()

func _tap(code: Key) -> void:
	_key(code, true)
	await _wait(0.08)
	_key(code, false)
	await _wait(rng.randf_range(0.14, 0.3))

## The person's control at a level 0..1 of pull (or 0 to let off).
func _hold(hand: String, level: float) -> void:
	match hand:
		"keys":
			_key(KEY_S, level > 0.0)
		"stick":
			# A pull level is the stick's square past the dead zone.
			_axis(0.0 if level <= 0.0 else 0.22 + 0.78 * sqrt(level))
		"mouse":
			var at := Vector2(800, 300)
			if level <= 0.0:
				_button(false, at)
				_motion(at)
			else:
				if not input.dragging():
					_button(true, at)
				_motion(at + Vector2(0, 10.0 + 260.0 * sqrt(level)))

## A block a person would try: a full layer's centre, not too low or high,
## not one that leaves a layer on one edge; some whim.
func _pick(tried: Dictionary) -> int:
	var s := tower.state()
	var best := -1
	var best_v := -1e9
	var layers := PullTower.layers_of(s)
	for li in range(layers.size()):
		var layer: PackedInt32Array = layers[li]
		for i in layer:
			if not turn.is_candidate(i) or tried.has(i):
				continue
			var v := rng.randf_range(0.0, 30.0)
			# Looking for the gap, as How to Play says: a short block shows a
			# sliver of shadow above it, a pixel or two at this distance, so
			# the person reads it worse than a normal bot (EYE 0.03).
			var tallest := 0.0
			for j in layer:
				if j != i:
					tallest = maxf(tallest, tower.dims[j].y)
			var gap := tallest - tower.dims[i].y + rng.randfn(0.0, EYE)
			if layer.size() == 3 and gap > 0.02:
				v += 60.0 + gap * 400.0
			if layer.size() == 3:
				var c := Vector3.ZERO
				for j in layer:
					c += PullTower.pos_of(s, j)
				c /= 3.0
				v += 40.0 if PullTower.pos_of(s, i).distance_to(c) < 0.5 else 10.0
			elif layer.size() == 2:
				v -= 60.0
			var frac := float(li) / maxf(1.0, float(layers.size() - 1))
			v -= 30.0 * absf(frac - 0.45)
			if v > best_v:
				best_v = v
				best = i
	return best

var _log: Array = []

func _human_turn(hand: String) -> Dictionary:
	_t = 0.0
	_log.clear()
	_seen.clear()
	var tried := {}
	await _wait(rng.randf_range(0.8, 1.6))  # look the tower over
	while turn.stage == PullTurn.Stage.SELECT or turn.stage == PullTurn.Stage.PULL:
		if turn.time_left < 1.0 or turn.timed_out:
			break
		var target := _pick(tried)
		if target < 0:
			break
		# Walk the cursor there with the arrows.
		var guard := 0
		while turn.sel != target and guard < 30:
			guard += 1
			var step := _toward(target)
			if step == Vector2i.ZERO:
				break
			await _tap(KEY_UP if step.y > 0 else (KEY_DOWN if step.y < 0 else (KEY_RIGHT if step.x > 0 else KEY_LEFT)))
		if turn.sel != target:
			turn.sel = target  # (the mouse would point at it)
		await _wait(rng.randf_range(0.3, 0.6))
		_grab_state = PackedFloat32Array()
		await _tap(KEY_SPACE)
		if turn.stage != PullTurn.Stage.PULL:
			continue
		var t0 := _t
		var out := await _work_it(hand)
		_hold(hand, 0.0)
		_log.append("%d(L%d) %s %.1fs grip%.2f" % [target, target / 3, out, _t - t0, tower.strain])
		if out == "free":
			break
		tried[target] = true
		if turn.stage == PullTurn.Stage.PULL:
			await _tap(KEY_ESCAPE)
		await _wait(0.3)
	# Carried over: pick a spot, set it down.
	var g := 0.0
	while turn.stage == PullTurn.Stage.CARRY and g < 3.0:
		await _wait(0.1)
		g += 0.1
	if turn.stage == PullTurn.Stage.PLACE:
		await _wait(rng.randf_range(0.3, 0.7))
		if rng.randf() < 0.5:
			await _tap(KEY_RIGHT if rng.randf() < 0.5 else KEY_LEFT)
		await _tap(KEY_SPACE)
	var timeout := false
	var g2 := 0.0
	while turn.stage != PullTurn.Stage.DONE and turn.stage != PullTurn.Stage.FALLING and g2 < 60.0:
		await _wait(0.1)
		g2 += 0.1
		if turn.timed_out and turn.stage < PullTurn.Stage.SETTLE and g2 > 1.5:
			timeout = true
			break
	_hold(hand, 0.0)
	print("[pull-human]   %s turn: %s -> %s in %.1f s (limit %.0f, downs %d)" % [hand, ", ".join(_log),
		["SELECT", "PULL", "CARRY", "PLACE", "LOWER", "SETTLE", "DONE", "FALLING"][turn.stage], _t, turn.limit, turn.downs.size()])
	return {"lost": turn.stage != PullTurn.Stage.DONE, "t": _t, "timeout": timeout}

## Poke it gently, watch, then pull or give up. "free", "pinched" or "risky".
func _work_it(hand: String) -> String:
	var level := 0.12
	_hold(hand, level)
	var start_t := _t
	var since_move := 0.0
	var last_s := 0.0
	while turn.stage == PullTurn.Stage.PULL:
		await _wait(1.0 / 30.0)
		if turn.timed_out:
			return "risky"
		var seen := _look()
		var hurry := turn.time_left < 7.0
		if float(seen.s) - last_s > 0.02:
			since_move = 0.0
			last_s = float(seen.s)
		else:
			since_move += 1.0 / 30.0
		# The layer above comes with it, or the tower rocks: let off and look.
		if not hurry and (float(seen.drag) > 0.14 or float(seen.sway) > 0.4):
			_hold(hand, 0.0)
			await _wait(0.5)
			var again := _look()
			if float(again.s) < 2.8 or float(again.drag) > 0.14:
				return "risky"
			level = 0.1
			_hold(hand, level)
			continue
		# Hard against it and not coming.
		if not hurry and float(seen.grip) > 0.85 and since_move > 0.9:
			return "pinched"
		# Coming easily: a little more.
		if float(seen.grip) < 0.4 and _t - start_t > 0.6:
			level = minf(level + 0.02, 0.55 if not hurry else 1.0)
			if hand != "keys":
				_hold(hand, level)
	return "free" if turn.stage == PullTurn.Stage.CARRY or turn.stage == PullTurn.Stage.PLACE else "risky"

func _toward(target: int) -> Vector2i:
	var rs := turn.rows()
	var at := Vector2i(-1, -1)
	var to := Vector2i(-1, -1)
	for r in range(rs.size()):
		var row: Array = rs[r]
		if row.find(turn.sel) >= 0:
			at = Vector2i(row.find(turn.sel), r)
		if row.find(target) >= 0:
			to = Vector2i(row.find(target), r)
	if at.x < 0 or to.x < 0:
		return Vector2i.ZERO
	if at.y != to.y:
		return Vector2i(0, 1 if to.y > at.y else -1)
	return Vector2i(1 if to.x > at.x else -1, 0) if at.x != to.x else Vector2i.ZERO
