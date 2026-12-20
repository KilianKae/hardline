extends Node
## Keepline played by models of people, headless, through real input: key
## and pad events go into Godot's Input, KeepLocal reads them, and
## KeepLocal.track_move turns them into the ward's move exactly as the
## scene does (the courtyard turned so the player's keep is at the bottom).
##   $GODOT --headless --path . res://tests/keep_human_test.tscn [-- --rounds=8] [--oracle]
## (a scene, not -s: KeepLocal needs the autoloads)
##
## A model sees the courtyard one reaction time late (its own ward too, so
## a keyboard player overshoots), guesses where the nearest incoming spark
## crosses its track (a novice only on straight lines, others see one or two
## wall bounces), with an error that shrinks as the spark comes closer. It
## holds a key for at least 70 ms at a time, or tilts the stick in
## proportion. Some sparks it tries to catch: it presses CATCH at the moment
## it expects contact, give or take its timing jitter, steers the aim at the
## opponent's heart while it holds, then lets go.
##
## Prints, per model and opponent: rounds won, bricks lost a minute, the
## share of sparks blocked, catches landed of those tried, what releases do,
## and round length. Then checks the floor: a casual player must beat easy
## bots most of the time, a novice must win some, and few catches may fail
## on timing alone.
## Exit code 1 if a check fails.

const DT := 1.0 / 60.0
const KeepScene = preload("res://scripts/keep/keep.gd")

var rounds := 8
var _fails := 0

class Model:
	var label := ""
	var reaction := 0.2
	## Misjudgement of where a spark crosses (radians, at a second out).
	var err := 0.1
	## Wall bounces it reads ahead.
	var foresight := 1
	var pad := false
	## Share of incoming sparks it tries to catch (when the catch is ready).
	var catch_rate := 0.3
	## How late it sees its own ward (it feels the key it holds).
	var own_delay := 0.06
	## Timing spread of the CATCH press (seconds).
	var jitter := 0.07
	func _init(p_label: String, p_reaction: float, p_err: float, p_foresight: int, p_pad: bool, p_catch: float, p_jitter: float) -> void:
		label = p_label
		reaction = p_reaction
		err = p_err
		foresight = p_foresight
		pad = p_pad
		catch_rate = p_catch
		jitter = p_jitter

## One person at the keyboard or pad for one round.
class Person:
	var m: Model
	var seat := 0
	var rot := 0.0
	var lv: KeepLocal
	var rng := RandomNumberGenerator.new()
	## What the eyes saw: [time, balls [[id, pos, vel, live, held_by]], off, aim, catch_cd]
	var seen: Array = []
	var key_plus := KEY_RIGHT
	var key_minus := KEY_LEFT
	var _now := 0.0
	var held_dir := 0
	var held_since := -10.0
	var threat := -1
	var threat_err := 0.0
	var threat_t := 0.0
	## Catching: when to press, until when to keep trying.
	var press_at := -1.0
	var give_up_at := -1.0
	var catching := false
	var tried_for := -1
	var release_at := -1.0
	var holding_seen := false
	var victim := -1
	# Stats.
	var tries := 0
	var landed := 0
	## The spark a catch is being tried on (-1: none), and when CATCH went down.
	var try_id := -1
	var pressed_t := -1.0
	## Failed tries: the spark bounced off the ward (CATCH too late, by
	## [seconds]), or the ward missed it.
	var late: Array = []
	var missed := 0
	var other := 0
	## When the tried spark bounced off without a catch (a late press may still save it).
	var bounced_t := -1.0
	var grace_saves := 0

	func _init(p_m: Model, p_seat: int, seed_value: int) -> void:
		m = p_m
		seat = p_seat
		rng.seed = seed_value
		rot = KeepScene.rot_for(seat)
		lv = KeepLocal.new(0, "pad:0" if m.pad else "")
		# The screen keys that push the ward toward the larger / smaller angle.
		var best := -2.0
		var worst := 2.0
		for k: Array in [[KEY_RIGHT, Vector2(1, 0)], [KEY_LEFT, Vector2(-1, 0)], [KEY_UP, Vector2(0, -1)], [KEY_DOWN, Vector2(0, 1)]]:
			var mv := KeepLocal.track_move(k[1], rot, seat)
			if mv > best:
				best = mv
				key_plus = k[0]
			if mv < worst:
				worst = mv
				key_minus = k[0]

	## Its own ward's offset as it knows it: `own_delay` ago.
	func _own(t: float, field := 2) -> float:
		for i in range(seen.size() - 1, -1, -1):
			if float(seen[i][0]) <= t - m.own_delay:
				return float(seen[i][field])
		return float(seen[0][field])

	func look(sim: KeepSim) -> void:
		var balls: Array = []
		for b: KeepSim.Ball in sim.balls:
			balls.append([b.id, b.pos, b.vel, not b.dead and b.wait <= 0.0, b.held_by])
		var s := sim.seats[seat]
		seen.append([sim.time, balls, s.off, s.aim, s.catch_cd])
		while seen.size() > 2 and float(seen[1][0]) <= sim.time - maxf(m.reaction, m.own_delay):
			seen.pop_front()

	## Decide and press keys for this frame (sim time `t`).
	func act(sim: KeepSim, t: float) -> void:
		_now = t
		if bounced_t >= 0.0 and t > bounced_t + KeepSim.CATCH_GRACE + 0.05:
			late.append(bounced_t - pressed_t if pressed_t >= 0.0 else 9.0)
			try_id = -1
			bounced_t = -1.0
		if try_id >= 0 and give_up_at >= 0.0 and t > give_up_at + 0.5:
			_close_try()
		var view: Array = seen[0]
		var c := KeepSim.corner(seat)
		var mid := KeepSim.mid_angle(seat)
		var off := _own(t)
		var holding := false
		var held_pos := Vector2.ZERO
		for b: Array in view[1]:
			if int(b[4]) == seat:
				holding = true
				held_pos = b[1]
		if holding:
			_aim(sim, view, held_pos)
			return
		if holding_seen:
			holding_seen = false
			release_at = -1.0
		# The nearest incoming spark and where it will cross.
		var best_t := INF
		var best_a := 0.0
		var best_id := -1
		for b: Array in view[1]:
			if not bool(b[3]) or int(b[4]) >= 0:
				continue
			var p: Vector2 = b[1]
			var v: Vector2 = b[2]
			var res := KeepSim.predict_cross(p, v, c, KeepSim.WARD_R + 17.0, 2.5, m.foresight)
			if res.is_empty():
				continue
			var a := ((res[1] as Vector2) - c).angle()
			if absf(angle_difference(mid, a)) > PI * 0.25 + 0.1:
				continue
			if float(res[0]) < best_t:
				best_t = float(res[0])
				best_a = a
				best_id = int(b[0])
		var target := 0.0
		if best_id >= 0:
			if best_id != threat:
				threat = best_id
				threat_err = rng.randfn(0.0, m.err)
			threat_t = float(view[0]) + best_t
			var left := threat_t - t
			target = angle_difference(mid, best_a) + threat_err * clampf(left, 0.2, 1.4)
			# Try to catch this one?
			if tried_for != best_id and float(view[4]) <= 0.0 and not catching:
				tried_for = best_id
				if rng.randf() < m.catch_rate:
					tries += 1
					_close_try()
					try_id = best_id
					pressed_t = -1.0
					press_at = threat_t - 0.06 + rng.randfn(0.0, m.jitter)
					give_up_at = threat_t + 0.35
		else:
			threat = -1
		var lim := sim.off_limit(seat)
		target = clampf(target, -lim, lim)
		_slide(target - off, t)
		# The catch button.
		var want := press_at >= 0.0 and t >= press_at and t < give_up_at
		if press_at >= 0.0 and t >= give_up_at:
			press_at = -1.0
		_catch_key(want)

	## A try that ended without a catch or a clear failure.
	func _close_try() -> void:
		if try_id >= 0:
			other += 1
		try_id = -1
		bounced_t = -1.0

	## What happened to spark `id` at this ward (events of the sim).
	func on_ward(id: int, t: float, caught: bool) -> void:
		if id != try_id:
			if caught and try_id >= 0:
				# Caught a different spark than the one it went for: still a catch.
				try_id = -1
				bounced_t = -1.0
			return
		if caught:
			if bounced_t >= 0.0:
				# Pressed just after the bounce: the grace pulled it back.
				grace_saves += 1
			try_id = -1
			bounced_t = -1.0
		elif bounced_t < 0.0:
			bounced_t = t

	func on_brick(t: float) -> void:
		if try_id >= 0 and t > press_at - 0.3 and t < give_up_at:
			missed += 1
			try_id = -1

	func _aim(sim: KeepSim, view: Array, held_pos: Vector2) -> void:
		if not holding_seen:
			holding_seen = true
			landed += 1
			press_at = -1.0
			victim = -1
			for o: KeepSim.Seat in sim.seats:
				if o.alive and o.index != seat:
					victim = o.index
			release_at = float(view[0]) + m.reaction + rng.randf_range(0.2, 0.6)
		var desired := 0.0
		if victim >= 0:
			var a := (held_pos - KeepSim.corner(seat)).angle()
			desired = clampf(angle_difference(a, (KeepSim.heart_pos(victim) - held_pos).angle()), -KeepSim.DEFLECT, KeepSim.DEFLECT)
		var aim := _own(sim.time, 3)
		# Steering the aim uses the same keys as sliding.
		_slide((desired - aim) * 0.35, float(view[0]) + m.reaction)
		_catch_key(sim.time < release_at + m.reaction)

	## Keys (or the stick) toward an offset error `d` along the track.
	func _slide(d: float, t: float) -> void:
		if m.pad:
			var x := clampf(d / 0.12, -1.0, 1.0) + rng.randfn(0.0, 0.08)
			var want := Vector2.ZERO
			# The stick axis that moves the ward that way on this screen.
			var dir_plus := _dir_of(key_plus)
			want = dir_plus * x
			_axis(JOY_AXIS_LEFT_X, want.x)
			_axis(JOY_AXIS_LEFT_Y, want.y)
			return
		var dir := 0
		if d > 0.035:
			dir = 1
		elif d < -0.035:
			dir = -1
		# Hold a key at least 70 ms; leave 40 ms between presses.
		if dir != held_dir:
			if held_dir != 0 and t - held_since < 0.07:
				return
			if held_dir == 0 and t - held_since < 0.04 and dir != 0:
				return
			if held_dir != 0:
				_key(key_plus if held_dir > 0 else key_minus, false)
			if dir != 0:
				_key(key_plus if dir > 0 else key_minus, true)
			held_dir = dir
			held_since = t

	func _dir_of(k: int) -> Vector2:
		return {KEY_RIGHT: Vector2(1, 0), KEY_LEFT: Vector2(-1, 0), KEY_UP: Vector2(0, -1), KEY_DOWN: Vector2(0, 1)}[k]

	func _catch_key(down: bool) -> void:
		if down == catching:
			return
		catching = down
		if down and pressed_t < 0.0:
			pressed_t = _now
		if m.pad:
			var e := InputEventJoypadButton.new()
			e.device = 0
			e.button_index = JOY_BUTTON_A
			e.pressed = down
			Input.parse_input_event(e)
		else:
			_key(KEY_SPACE, down)

	func _key(code: int, down: bool) -> void:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.pressed = down
		Input.parse_input_event(e)

	func _axis(axis: int, v: float) -> void:
		var e := InputEventJoypadMotion.new()
		e.device = 0
		e.axis = axis
		e.axis_value = clampf(v, -1.0, 1.0)
		Input.parse_input_event(e)

	func clear() -> void:
		for k in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_SPACE]:
			_key(k, false)
		_axis(JOY_AXIS_LEFT_X, 0.0)
		_axis(JOY_AXIS_LEFT_Y, 0.0)
		var e := InputEventJoypadButton.new()
		e.device = 0
		e.button_index = JOY_BUTTON_A
		e.pressed = false
		Input.parse_input_event(e)
		Input.flush_buffered_events()

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--rounds="):
			rounds = int(a.get_slice("=", 1))
	_input_checks()
	var models := [
		Model.new("novice keys", 0.26, 0.17, 0, false, 0.15, 0.09),
		Model.new("casual keys", 0.21, 0.11, 1, false, 0.3, 0.07),
		Model.new("expert keys", 0.16, 0.07, 2, false, 0.45, 0.05),
		Model.new("casual pad", 0.21, 0.11, 1, true, 0.3, 0.07),
	]
	if "--oracle" in OS.get_cmdline_user_args():
		models = [Model.new("oracle keys", 0.0, 0.0, 4, false, 0.4, 0.0)]
		models[0].own_delay = 0.0
	# --hard-only: just the casual models against a hard bot (a quick check of
	# whether a good player can still beat one).
	if "--hard-only" in OS.get_cmdline_user_args():
		for m: Model in [models[1], models[3]]:
			_duel(m, 2)
		preload("res://tests/test_quit.gd").now(get_tree(), 0)
		return
	var results := {}
	for m: Model in models:
		for skill in range(3):
			results["%s/%d" % [m.label, skill]] = _duel(m, skill)
	print("[keep-human] 4 keeps: the model at the bottom against three bots")
	for m: Model in models.slice(0, 2):
		for skill in [0, 1]:
			_four(m, skill)
	# The floor: people must be able to play this.
	if not results.has("casual keys/0"):
		preload("res://tests/test_quit.gd").now(get_tree(), 0)
		return
	var casual_easy: Dictionary = results["casual keys/0"]
	_check(float(casual_easy.won) / rounds >= 0.6, "a casual keyboard player beats easy bots in most rounds (%d of %d)" % [casual_easy.won, rounds])
	var novice_easy: Dictionary = results["novice keys/0"]
	_check(float(novice_easy.won) / rounds >= 0.3, "a novice wins some rounds against easy bots (%d of %d)" % [novice_easy.won, rounds])
	for k: String in results:
		var r: Dictionary = results[k]
		# With the ward in place, a press at human timing must catch: few
		# tries fail on timing alone (the late-press grace covers the rest).
		var timed: int = r.landed + (r.late as Array).size()
		if timed >= 10:
			_check(float((r.late as Array).size()) / timed <= 0.15, "%s: CATCH at human timing works (%d of %d too late)" % [k, (r.late as Array).size(), timed])
	print("[keep-human] %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))
	preload("res://tests/test_quit.gd").now(get_tree(), 1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		print("[keep-human] FAIL: " + what)

## The real input path: keys and the stick slide the bottom keep's ward the
## way they point on screen; aiming a held spark follows the same keys.
func _input_checks() -> void:
	var lv := KeepLocal.new(0, "")
	var rot := KeepScene.rot_for(0)
	var p := Person.new(Model.new("probe", 0.0, 0.0, 0, false, 0.0, 0.0), 0, 1)
	p._key(KEY_RIGHT, true)
	Input.flush_buffered_events()
	var right := KeepLocal.track_move(lv.direction(), rot, 0)
	p._key(KEY_RIGHT, false)
	p._key(KEY_A, true)
	Input.flush_buffered_events()
	var left := KeepLocal.track_move(lv.direction(), rot, 0)
	p._key(KEY_A, false)
	Input.flush_buffered_events()
	# Seat 0 drawn at the bottom: "right" must move the ward to screen right.
	var sim := KeepSim.new(3)
	sim.start_round([0, 2])
	var before := (KeepScene.screen_of(rot, KeepSim.corner(0) + Vector2.from_angle(sim.ward_angle(0)) * KeepSim.WARD_R))
	sim.seats[0].move = right
	for i in range(10):
		sim.step(DT)
	var after := (KeepScene.screen_of(rot, KeepSim.corner(0) + Vector2.from_angle(sim.ward_angle(0)) * KeepSim.WARD_R))
	_check(right > 0.99 and left < -0.99, "arrow right / A drive the ward at full speed (%.2f / %.2f)" % [right, left])
	_check(after.x > before.x + 20.0, "pressing right slides the ward to the right on screen (%.0f -> %.0f)" % [before.x, after.x])
	# A held spark: right turns the shot to the right on screen.
	sim.seats[0].off = 0.0
	sim.balls.clear()
	sim.running = true
	var b := KeepSim.Ball.new()
	var a := sim.ward_angle(0)
	b.pos = Vector2.from_angle(a) * 330.0
	b.vel = -Vector2.from_angle(a) * 420.0
	sim.balls.append(b)
	sim.seats[0].hold = true
	sim.seats[0].move = 0.0
	for i in range(30):
		sim.step(DT)
	sim.seats[0].move = right
	for i in range(15):
		sim.step(DT)
	sim.seats[0].hold = false
	sim.seats[0].move = 0.0
	sim.step(DT)
	var dir_screen := KeepScene.screen_of(rot, b.pos + b.vel) - KeepScene.screen_of(rot, b.pos)
	_check(dir_screen.x > 0.0 and dir_screen.y < 0.0, "steering right while holding fires up and to the right (%s)" % dir_screen)
	# The pad: the stick does the same.
	p._axis(JOY_AXIS_LEFT_X, 1.0)
	Input.flush_buffered_events()
	var stick := KeepLocal.track_move(KeepLocal.new(0, "pad:0").direction(), rot, 0)
	p.clear()
	_check(stick > 0.99, "the stick pushed right slides the ward right (%.2f)" % stick)

## Seat 0: the model, seat 2: a bot. Returns the tallies.
func _duel(m: Model, skill: int) -> Dictionary:
	var out := {"won": 0, "lost_bricks": 0, "blocks": 0, "tries": 0, "landed": 0, "releases": 0, "rel_brick": 0, "secs": 0.0, "late": [], "missed": 0, "grace": 0}
	for r in range(rounds):
		var sim := KeepSim.new(r * 4231 + skill * 17 + hash(m.label) % 1000 + 1)
		sim.start_round([0, 2])
		sim.running = true
		var p := Person.new(m, 0, r * 7 + 3)
		var bot := KeepBot.new(2, skill, r * 11 + 5)
		_play(sim, p, [bot], out)
		if sim.winner == 0:
			out.won += 1
	var mins: float = out.secs / 60.0
	print("[keep-human] %-11s vs %-6s bot: won %2d/%d  bricks lost %.1f/min  blocked %.0f%%  catches %d/%d  releases->brick %d/%d  round %.0f s" % [
		m.label, ["easy", "normal", "hard"][skill], out.won, rounds, out.lost_bricks / maxf(mins, 0.01),
		100.0 * out.blocks / maxi(1, out.blocks + out.lost_bricks), out.landed, out.tries, out.rel_brick, out.releases, out.secs / rounds])
	var late: Array = out.late
	var never := late.count(9.0)
	var lates: Array = late.filter(func(x: float) -> bool: return x < 9.0)
	lates.sort()
	print("[keep-human]     %d catches saved by the late-press grace; failed: %d too late (%d pressed after the grace, %d not at all), %d missed by the ward" % [
		out.grace, late.size(), lates.size(), never, out.missed])
	return out

func _four(m: Model, skill: int) -> void:
	var out := {"won": 0, "lost_bricks": 0, "blocks": 0, "tries": 0, "landed": 0, "releases": 0, "rel_brick": 0, "secs": 0.0, "late": [], "missed": 0, "grace": 0}
	var place := 0.0
	for r in range(rounds):
		var sim := KeepSim.new(r * 977 + skill * 3 + 11)
		sim.start_round([0, 1, 2, 3])
		sim.running = true
		var p := Person.new(m, 0, r * 13 + 1)
		var bots: Array = []
		for i in [1, 2, 3]:
			bots.append(KeepBot.new(i, skill, r * 5 + i))
		_play(sim, p, bots, out)
		if sim.winner == 0:
			out.won += 1
		# Place: 1 for a win, else 4 - (keeps that fell before it).
		place += 1.0 if sim.winner == 0 else 4.0 - float(sim.seats[0].out_order - 1)
	print("[keep-human] %-11s vs 3 %-6s bots: won %2d/%d (even odds %d)  mean place %.1f  bricks lost %.1f/min  blocked %.0f%%" % [
		m.label, ["easy", "normal", "hard"][skill], out.won, rounds, rounds / 4, place / rounds,
		out.lost_bricks / maxf(out.secs / 60.0, 0.01), 100.0 * out.blocks / maxi(1, out.blocks + out.lost_bricks)])

func _play(sim: KeepSim, p: Person, bots: Array, out: Dictionary) -> void:
	var t0 := sim.time
	var released := {}
	while not sim.over and sim.time < KeepSim.HARD_CAP:
		p.look(sim)
		p.act(sim, sim.time)
		Input.flush_buffered_events()
		var s := sim.seats[p.seat]
		s.move = KeepLocal.track_move(p.lv.direction(), p.rot, p.seat)
		s.hold = p.lv.catching()
		for bot: KeepBot in bots:
			bot.think(sim, DT)
		sim.step(DT)
		for ev: Array in sim.drain_events():
			var kind := int(ev[0])
			if kind == KeepSim.Ev.WARD and int(ev[1]) == p.seat:
				out.blocks += 1
				p.on_ward(int(ev[2]), sim.time, false)
			elif kind == KeepSim.Ev.CATCH and int(ev[1]) == p.seat:
				out.blocks += 1
				p.on_ward(int(ev[2]), sim.time, true)
			elif kind == KeepSim.Ev.BRICK and int(ev[1]) == p.seat:
				out.lost_bricks += 1
				p.on_brick(sim.time)
			elif kind == KeepSim.Ev.RELEASE and int(ev[1]) == p.seat:
				out.releases += 1
				released[int(ev[2])] = sim.time
			elif kind == KeepSim.Ev.BRICK and int(ev[1]) != p.seat:
				for id: int in released.keys():
					if sim.time - float(released[id]) < 2.0:
						out.rel_brick += 1
						released.erase(id)
						break
		if not s.alive:
			break
	# A knocked-out model stops here: the rest is bots.
	out.secs += sim.time - t0
	out.tries += p.tries
	out.landed += p.landed
	out.late.append_array(p.late)
	out.missed += p.missed
	out.grace += p.grace_saves
	p.clear()
	while not sim.over and sim.time < KeepSim.HARD_CAP:
		for bot: KeepBot in bots:
			bot.think(sim, DT)
		sim.step(DT)
		sim.drain_events()
