extends SceneTree
## Pitline's board physics and mazes, headless (no scene, no network):
##   $GODOT --headless --path . -s res://tests/pitline_sim_test.gd
## Checks every maze parses and has a line through it, the rolling physics
## (5/7 g sin θ, rolling resistance, knob gearing, walls, rims and holes),
## falls and respawns, checkpoints, determinism, and that bots finish every
## maze. Exit code 1 on any failure.

var failures: Array[String] = []

func _initialize() -> void:
	_mazes()
	_gravity_frame()
	_rolling()
	_resistance()
	_gearing()
	_walls()
	_bumpers_and_pace()
	_holes()
	_fall_and_respawn()
	_checkpoints_and_finish()
	_jolt()
	_determinism()
	_bots()
	if failures.is_empty():
		print("[pitline-test] all passed")
	else:
		for f in failures:
			print("[pitline-test] FAIL: ", f)
	preload("res://tests/test_quit.gd").now(self, 0 if failures.is_empty() else 1)

func check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)

## An open test board: a 26 x 20 room with one hole at row 11, col 14.
func _room(with_hole := false, extra := {}) -> PitMaze:
	var rows: Array = []
	for r in range(PitMaze.ROWS):
		var line := ""
		for c in range(PitMaze.COLS):
			var ch := "."
			if r == 0 or c == 0 or r == PitMaze.ROWS - 1 or c == PitMaze.COLS - 1:
				ch = "#"
			elif r == 2 and c == 2:
				ch = "S"
			elif r == 19 and c == 25:
				ch = "G"
			elif with_hole and r == 11 and c == 14:
				ch = "o"
			elif extra.has(Vector2i(c, r)):
				ch = extra[Vector2i(c, r)]
			line += ch
		rows.append(line)
	var m := PitMaze.parse("room", "Room", rows)
	check(m.problems.is_empty(), "test room: %s" % m.describe())
	return m

func _roll_sim(m: PitMaze, at: Vector2) -> PitSim:
	var s := PitSim.new(m)
	s.practice()
	s.pos = at
	s.step(PitSim.STEP)  # leaves HOLD
	return s

func _mazes() -> void:
	for id: String in PitMazes.ids():
		var m := PitMazes.get_maze(id)
		print("[pitline-test] ", m.describe())
		check(m.problems.is_empty(), "maze %s: %s" % [id, m.describe()])
		check(m.path.size() > 10 and m.length > 0.5, "maze %s: short line" % id)
		check(m.cp_s.size() == m.checkpoints.size() + 1, "maze %s: checkpoint arcs" % id)
		for i in range(m.cp_s.size() - 1):
			check(m.cp_s[i] < m.cp_s[i + 1], "maze %s: checkpoint %d out of order on the line" % [id, i + 1])
	# The parser refuses broken grids.
	var bad := PitMaze.parse("bad", "Bad", ["####"])
	check(not bad.problems.is_empty(), "a 1-row maze parsed")

func _gravity_frame() -> void:
	for t: Vector2 in [Vector2(0.05, 0.0), Vector2(0.0, -0.07), Vector2(0.08, 0.06), Vector2(-0.03, 0.09)]:
		var b := PitSim.board_basis(t)
		var g_local := b.inverse() * Vector3(0, -PitSim.G, 0)
		var mine := PitSim.local_gravity(t)
		check(Vector3(mine.x, -mine.y, mine.z).distance_to(g_local) < 1e-4, "local gravity %s != basis %s" % [mine, g_local])
	# Positive roll lowers the right side (+x), positive pitch the near side (+z).
	var b2 := PitSim.board_basis(Vector2(0.05, 0.0))
	check((b2 * Vector3(1, 0, 0)).y < 0.0, "roll sign")
	var b3 := PitSim.board_basis(Vector2(0.0, 0.05))
	check((b3 * Vector3(0, 0, 1)).y < 0.0, "pitch sign")

## A ball let go on a held tilt accelerates at 5/7 g sin θ (less rolling
## resistance and air).
func _rolling() -> void:
	var m := _room()
	var s := _roll_sim(m, PitMaze.cell_center(11, 4))
	s.tilt = Vector2(0.06, 0.0)
	s.input = Vector2(0.06 / PitSim.MAX_TILT, 0.0)
	var t := 0.0
	while t < 0.25:
		s.step(PitSim.STEP)
		t += PitSim.STEP
	# Rolling drag k: v(t) = a / k · (1 - e^(-k t)).
	var acc := 5.0 / 7.0 * PitSim.G * sin(0.06) - PitSim.C_RR * PitSim.G
	var k := PitSim.AIR
	var expect := acc / k * (1.0 - exp(-k * t)) if k > 0.0 else acc * t
	var got := s.vel.x
	print("[pitline-test] rolling: %.3f m/s after %.2f s (5/7 g sin θ - C_rr g with drag %.1f/s: %.3f)" % [got, t, k, expect])
	check(absf(got - expect) / expect < 0.04, "rolling speed %.3f, want %.3f" % [got, expect])
	check(absf(s.vel.y) < 1e-6, "rolling drifted sideways")
	# Pitch rolls it toward the player.
	var s2 := _roll_sim(m, PitMaze.cell_center(4, 8))
	s2.tilt = Vector2(0.0, 0.05)
	s2.input = Vector2(0.0, 0.05 / PitSim.MAX_TILT)
	for i in range(60):
		s2.step(PitSim.STEP)
	check(s2.vel.y > 0.05 and absf(s2.vel.x) < 1e-6, "pitch should roll the ball to +z")

func _resistance() -> void:
	var m := _room()
	# 0.2 degrees: rolling resistance holds it.
	var s := _roll_sim(m, PitMaze.cell_center(11, 8))
	s.tilt = Vector2(0.0035, 0.0)
	s.input = Vector2(0.0035 / PitSim.MAX_TILT, 0.0)
	var from := s.pos
	for i in range(480):
		s.step(PitSim.STEP)
	check(s.pos.distance_to(from) < 1e-6, "ball crept on a 0.2° board (%.5f m)" % s.pos.distance_to(from))
	# 1 degree: it rolls.
	s.tilt = Vector2(0.0175, 0.0)
	s.input = Vector2(0.0175 / PitSim.MAX_TILT, 0.0)
	for i in range(240):
		s.step(PitSim.STEP)
	check(s.pos.x - from.x > 0.01, "ball did not roll on a 1° board")
	# Level again: a rolling ball coasts to a stop.
	s.input = Vector2.ZERO
	s.tilt = Vector2.ZERO
	s.pos = PitMaze.cell_center(11, 3)
	s.vel = Vector2(0.15, 0.0)
	var stop_t := 0.0
	while s.vel.length() > 0.0 and stop_t < 10.0:
		s.step(PitSim.STEP)
		s.tilt = Vector2.ZERO
		stop_t += PitSim.STEP
	print("[pitline-test] coast from 0.15 m/s: %.2f s, %.3f m" % [stop_t, s.pos.x - PitMaze.cell_center(11, 3).x])
	# Let go and it settles: soon, but it still rolls on a little.
	check(stop_t > 0.6 and stop_t < 2.0, "coasting took %.2f s" % stop_t)
	check(s.pos.x - PitMaze.cell_center(11, 3).x > 0.03, "coasted only %.3f m" % (s.pos.x - PitMaze.cell_center(11, 3).x))

## The knobs: input asks, gearing limits the turning speed and the hand's
## spin-up.
func _gearing() -> void:
	var s := PitSim.new(_room())
	s.input = Vector2(1.0, -1.0)
	var t := 0.0
	var max_rate := 0.0
	var reached := -1.0
	while t < 1.5:
		var before := s.tilt
		s.step(PitSim.STEP)
		t += PitSim.STEP
		max_rate = maxf(max_rate, absf(s.tilt.x - before.x) / PitSim.STEP)
		if reached < 0.0 and s.tilt.x >= PitSim.MAX_TILT * 0.98:
			reached = t
	print("[pitline-test] knob full tilt in %.2f s, top rate %.2f rad/s" % [reached, max_rate])
	check(max_rate <= PitSim.TILT_RATE + 1e-4, "tilt turned at %.3f rad/s" % max_rate)
	check(reached > PitSim.MAX_TILT / PitSim.TILT_RATE and reached < 0.6, "full tilt after %.2f s" % reached)
	check(absf(s.tilt.y + s.tilt.x) < 1e-4, "the two knobs moved differently")
	check(s.tilt.x <= PitSim.MAX_TILT + 1e-6, "tilt past the stop")
	# Reversing takes the hand's spin-up: after 50 ms it still leans the old way.
	s.input = Vector2(-1.0, 1.0)
	for i in range(12):
		s.step(PitSim.STEP)
	check(s.tilt.x > 0.0, "reversed in under 50 ms")

func _walls() -> void:
	var m := _room()
	var s := _roll_sim(m, PitMaze.cell_center(11, 4))
	s.vel = Vector2(-0.3, 0.0)
	var min_x := 1.0
	var v_in := 0.0
	var v_out := 0.0
	for i in range(120):
		var before := s.vel.x
		s.step(PitSim.STEP)
		min_x = minf(min_x, s.pos.x)
		if before < 0.0 and s.vel.x > 0.0:
			v_in = -before
			v_out = s.vel.x
	var wall_face := -PitMaze.W * 0.5 + PitMaze.CELL
	check(min_x >= wall_face + PitSim.BALL_R - 0.0002, "ball went into the wall (%.4f < %.4f)" % [min_x, wall_face + PitSim.BALL_R])
	check(s.vel.x > 0.0, "ball did not bounce back")
	var ratio := v_out / maxf(v_in, 1e-6)
	print("[pitline-test] wall bounce keeps %.2f of the speed" % ratio)
	check(ratio > 0.3 and ratio < 0.5, "bounce ratio %.2f" % ratio)
	var hit := false
	for e: Array in s.events:
		hit = hit or e[0] == "wall"
	check(hit, "no wall event")

func _holes() -> void:
	var m := _room(true)
	var hole := m.holes[0]
	# Resting just over the rim: the edge pulls it in.
	var s := _roll_sim(m, hole + Vector2(PitMaze.HOLE_R - 0.0008, 0.0))
	var sank := false
	for i in range(240):
		s.step(PitSim.STEP)
		if s.state == PitSim.State.SINK:
			sank = true
			break
	check(sank, "a ball on the rim did not drop in")
	# Just outside the rim: solid floor, nothing happens.
	var s2 := _roll_sim(m, hole + Vector2(PitMaze.HOLE_R + 0.0005, 0.0))
	for i in range(240):
		s2.step(PitSim.STEP)
	check(s2.state == PitSim.State.ROLL and s2.vel.length() < 1e-6, "a ball next to a hole moved")
	# Grazing the rim: slow drops in, fast skims past.
	var line := hole.y - (PitMaze.HOLE_R - 0.0016)
	var slow := _cross(m, line, 0.1)
	var fast := _cross(m, line, 0.6)
	print("[pitline-test] grazing a hole by 1.6 mm: slow %s, fast %s" % ["falls" if slow else "passes", "falls" if fast else "passes"])
	check(slow, "a slow ball grazing the rim did not fall")
	check(not fast, "a fast ball grazing the rim fell")
	# Straight over the middle: in at a careful speed; fast enough, it hops it.
	var hop := -1.0
	for v: float in [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.8, 1.0]:
		if not _cross(m, hole.y, v):
			hop = v
			break
	print("[pitline-test] over the middle of a hole: hops it from %.1f m/s" % hop)
	check(_cross(m, hole.y, 0.12), "a ball over the middle of a hole did not fall")
	check(hop < 0.0 or hop >= 0.3, "a ball hopped a hole at only %.1f m/s" % hop)

func _cross(m: PitMaze, z: float, v: float) -> bool:
	var s := _roll_sim(m, Vector2(m.holes[0].x - 0.025, z))
	s.vel = Vector2(v, 0.0)
	for i in range(480):
		s.step(PitSim.STEP)
		s.tilt = Vector2.ZERO
		if s.state == PitSim.State.SINK:
			return true
	return false

func _fall_and_respawn() -> void:
	var m := _room(true)
	var s := _roll_sim(m, m.holes[0] + Vector2(0.001, 0.0))
	s.running = true
	var fell := false
	var back := false
	var t := 0.0
	while t < 4.0:
		s.step(PitSim.STEP)
		t += PitSim.STEP
		for e: Array in s.events:
			fell = fell or e[0] == "fall"
			back = back or e[0] == "respawn"
		s.events.clear()
		if back and s.state == PitSim.State.ROLL:
			break
	check(fell and back, "no fall / respawn")
	check(s.falls == 1, "falls %d" % s.falls)
	check(s.pos.distance_to(m.start) < 1e-6, "respawned at %s, not the start" % s.pos)
	var cost := PitSim.SINK_TIME + PitSim.AWAY_TIME + PitSim.HOLD_TIME
	print("[pitline-test] a fall costs %.2f s (clock %.2f)" % [cost, s.clock])
	check(absf(s.clock - cost) < 0.05, "fall cost %.2f s, want %.2f" % [s.clock, cost])

func _checkpoints_and_finish() -> void:
	var m := PitMazes.get_maze("maple_run")
	var s := PitSim.new(m)
	s.release()
	s.step(PitSim.STEP)
	# Teleport through the checkpoints in order (skipping one counts nothing).
	s.pos = m.checkpoints[1]
	s.step(PitSim.STEP)
	check(s.cp == 0, "checkpoint 2 counted before 1")
	for i in range(m.checkpoints.size()):
		s.pos = m.checkpoints[i]
		s.vel = Vector2.ZERO
		s.step(PitSim.STEP)
		check(s.cp == i + 1, "checkpoint %d not counted" % (i + 1))
	# Into the goal cup: finished.
	s.pos = m.goal + Vector2(0.001, 0.0)
	var done := false
	for i in range(480):
		s.step(PitSim.STEP)
		if s.state == PitSim.State.DONE:
			done = true
			break
	check(done and s.finish_time > 0.0, "the goal did not finish")
	# The goal before every checkpoint is just a hole.
	var s2 := PitSim.new(m)
	s2.release()
	s2.step(PitSim.STEP)
	s2.pos = m.goal + Vector2(0.001, 0.0)
	for i in range(480):
		s2.step(PitSim.STEP)
	check(s2.state != PitSim.State.DONE and s2.falls == 1, "the goal finished without checkpoints")
	# put_back: the host's correction.
	s.put_back(1)
	check(s.cp == 1 and s.pos == m.checkpoints[0] and s.state == PitSim.State.HOLD, "put_back")

func _jolt() -> void:
	var s := _roll_sim(_room(), PitMaze.cell_center(11, 14))
	s.jolt()
	check(absf(s.vel.length() - PitSim.JOLT) < 1e-6 and s.shake > 0.0, "jolt")

func _determinism() -> void:
	var m := PitMazes.get_maze("switchback")
	var a := PitSim.new(m, 3)
	var b := PitSim.new(m, 3)
	var ba := PitBot.new(a, 2, 11)
	var bb := PitBot.new(b, 2, 11)
	a.release()
	b.release()
	for i in range(240 * 6):
		a.input = ba.drive(PitSim.STEP)
		b.input = bb.drive(PitSim.STEP)
		a.step(PitSim.STEP)
		b.step(PitSim.STEP)
		if i % 4 == 0:
			a.advance(0.0)
			b.advance(0.0)
	check(a.pos == b.pos and a.vel == b.vel and a.tilt == b.tilt, "same inputs, different boards")

## Every maze can be finished by a bot (hard and normal), in reasonable time.
func _bots() -> void:
	for id: String in PitMazes.ids():
		var m := PitMazes.get_maze(id)
		for skill in [2, 1, 0]:
			var times: Array = []
			var falls := 0
			var done := 0
			for seed in range(4):
				var s := PitSim.new(m, seed)
				var bot := PitBot.new(s, skill, 100 + seed)
				s.release()
				var t := 0.0
				while t < 240.0 and s.state != PitSim.State.DONE:
					s.input = bot.drive(1.0 / 60.0)
					s.advance(1.0 / 60.0)
					t += 1.0 / 60.0
				falls += s.falls
				if s.state == PitSim.State.DONE:
					done += 1
					times.append(s.finish_time)
			var avg := 0.0
			for x: float in times:
				avg += x / times.size()
			print("[pitline-test] bot %s on %s: %d/4 finished, avg %.1f s, %d falls" % [["easy", "normal", "hard"][skill], id, done, avg, falls])
			if skill >= 1:
				check(done >= 3, "%s bots finished %s only %d/4 times" % [["easy", "normal", "hard"][skill], id, done])
			if skill == 2 and done > 0:
				check(avg < 120.0, "hard bots took %.1f s on %s" % [avg, id])

func _bumpers_and_pace() -> void:
	check(float(PitBot.PACE_MAX[0]) <= 1.55, "easy bot PACE_MAX softened (got %.2f)" % float(PitBot.PACE_MAX[0]))
	var m := _room(false, {Vector2i(14, 11): "b"})
	check(m.problems.is_empty() and m.bumpers.size() == 1, "bumper peg parses cleanly")
	var s := PitSim.new(m)
	s.practice()
	s.step(PitSim.STEP)  # transition HOLD -> ROLL
	var bp := m.bumpers[0]
	s.pos = bp - Vector2(PitSim.BALL_R + PitMaze.BUMPER_R + 0.004, 0.0)
	s.vel = Vector2(0.12, 0.0)
	var hit := false
	for i in range(40):
		s.step(PitSim.STEP)
		for e: Array in s.events:
			if e[0] == "bumper":
				hit = true
		s.events.clear()
	check(hit and s.vel.x < -0.05, "brass bumper peg bounces the steel ball elastically")
