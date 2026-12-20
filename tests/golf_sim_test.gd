extends SceneTree
## Puttline's simulation, headless (no scene, no network):
##   - power maps onto roll distance; a straight putt rolls about that far
##   - every hole builds: tee spots clear, the cup reachable on the field
##   - rails never let a full-power putt escape the felt
##   - the cup: a gentle putt drops, a fast one rattles over
##   - water: back to the putt spot plus one; knocked in: no penalty
##   - two balls knock apart with momentum kept
##   - tunnels, the loop (fast goes round, slow comes back) and the kicker
##   - stroke limit: a ball resting on its last stroke is picked up
##   - whole holes with bots at every skill end well inside the time limit,
##     and a report of strokes per hole (the tuning numbers)
##   - the Puttline messages pass Proto's schema
## Exit code 1 on any failure.
##   $GODOT --headless --path . -s res://tests/golf_sim_test.gd
##   (-- --golf-report for the per-hole bot table only)

var _fails := 0

func _init() -> void:
	var report_only := "--golf-report" in OS.get_cmdline_user_args()
	if not report_only:
		_power()
		_holes()
		_escape()
		_cup()
		_water()
		_knock()
		_pieces()
		_limit()
		_proto()
		_ties()
	_bot_holes(report_only)
	print("[golf-test] %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))
	preload("res://tests/test_quit.gd").now(self, 1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		print("[golf-test] FAIL: " + what)

## Ties on strokes: countback from the last hole, and the line the podium says.
func _ties() -> void:
	var a := PackedInt32Array([3, 2, 3])
	var b := PackedInt32Array([2, 3, 3])
	_check(GolfSim.countback(a, b) == -1 and GolfSim.countback_hole(a, b) == 1, "countback: hole 3 level, hole 2 decides (a 2 beats b 3)")
	_check(GolfSim.countback(b, a) == 1, "countback is symmetric")
	_check(GolfSim.countback(a, a) == 0 and GolfSim.countback_hole(a, a) == -1, "level on every hole")
	var why := GolfSim.tie_reason(8, 8, 3, 3, a, b, "BOGEY", "TEE", 3)
	print("[golf-tie] " + why)
	_check(why.contains("hole 2 decides") and why.contains("BOGEY 2") and why.contains("TEE 3"), "the podium names the deciding hole")
	_check(GolfSim.tie_reason(8, 8, 3, 2, a, b, "BOGEY", "TEE", 3).contains("holed 3 of 3"), "more holes holed comes first")
	_check(GolfSim.tie_reason(8, 9, 3, 3, a, b, "BOGEY", "TEE", 3) == "", "no tie, no reason")

func _flat_hole() -> GolfHole:
	return GolfHole.build("flat", {"green": [Rect2(0, 0, 2000, 600)], "tee": [Vector2(100, 300), Vector2(1, 0)], "cup": Vector2(1900, 560)})

func _roll_until_rest(sim: GolfSim, max_t := 12.0) -> void:
	var t := 0.0
	while t < max_t:
		sim.step_fixed()
		t += GolfPhysics.DT
		var moving := false
		for b: GolfPhysics.Ball in sim.balls.values():
			moving = moving or b.moving()
		if not moving:
			return

func _power() -> void:
	for p: float in [0.1, 0.4, 0.8]:
		var sim := GolfSim.new(_flat_hole())
		sim.open = true
		var b := sim.add_ball(1)
		b.pos = Vector2(100, 300)
		sim.shoot(1, 0.0, p)
		_roll_until_rest(sim)
		var want := GolfPhysics.DIST_MIN + p * (GolfPhysics.DIST_MAX - GolfPhysics.DIST_MIN)
		var got := b.pos.x - 100.0
		_check(absf(got - want) < want * 0.04 + 4.0, "power %.1f rolls %.0f (want %.0f)" % [p, got, want])

func _holes() -> void:
	for cid: String in GolfCourses.ORDER:
		for hid: String in GolfCourses.course(cid).holes:
			var h := GolfCourses.build(hid)
			_check(h.green.size() >= 1, "%s has felt" % hid)
			_check(h.on_green(h.cup), "%s cup on the felt" % hid)
			var f := GolfField.new(h)
			for i in range(8):
				var p := h.tee_slot(i)
				_check(h.clear_at(p), "%s tee spot %d clear (%s)" % [hid, i, p])
				_check(f.at(p) < GolfField.FAR, "%s tee spot %d reaches the cup" % [hid, i])
			_check(h.bounds.size.x <= 1000.0 and h.bounds.size.y <= 620.0 and h.bounds.position.x >= 0.0 and h.bounds.position.y >= 0.0,
				"%s fits the frame (%s)" % [hid, h.bounds])
			_check(h.par >= 2 and h.limit > h.par and h.time_limit >= 30.0, "%s par/limit/time sane" % hid)

func _escape() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for cid: String in GolfCourses.ORDER:
		for hid: String in GolfCourses.course(cid).holes:
			var h := GolfCourses.build(hid)
			var escaped := 0
			for k in range(24):
				var sim := GolfSim.new(h)
				sim.open = true
				var b := sim.add_ball(1)
				sim.shoot(1, rng.randf() * TAU, 1.0)
				for _i in range(int(6.0 / GolfPhysics.DT)):
					sim.step_fixed()
					if b.state == GolfPhysics.State.ROLL and not h.on_green(b.pos):
						escaped += 1
						break
					if b.state == GolfPhysics.State.OUT:
						break
			_check(escaped == 0, "%s: no full-power putt leaves the felt (%d did)" % [hid, escaped])

func _cup() -> void:
	var h := _flat_hole()
	h.cup = Vector2(400, 300)
	var sim := GolfSim.new(h)
	sim.open = true
	var b := sim.add_ball(1)
	b.pos = Vector2(100, 300)
	sim.shoot(1, 0.0, GolfPhysics.power_for(330.0))
	_roll_until_rest(sim)
	_check(b.state == GolfPhysics.State.SUNK, "a gentle putt at the cup drops (state %d at %s)" % [b.state, b.pos])
	sim = GolfSim.new(h)
	sim.open = true
	b = sim.add_ball(1)
	b.pos = Vector2(100, 300)
	sim.shoot(1, 0.0, 1.0)
	_roll_until_rest(sim)
	_check(b.state != GolfPhysics.State.SUNK and b.pos.x > 500.0, "a full-power putt rattles over the cup")
	var lipped := false
	for e: Array in sim.drain_events():
		lipped = lipped or int(e[0]) == GolfPhysics.Ev.LIP
	_check(lipped, "the rattle reports a lip-out")
	# Just off line, a bit firm: the well curls it in or it lips out, never ignores it.
	sim = GolfSim.new(h)
	sim.open = true
	b = sim.add_ball(1)
	b.pos = Vector2(100, 309)
	sim.shoot(1, 0.0, GolfPhysics.power_for(360.0))
	_roll_until_rest(sim)
	var touched := b.state == GolfPhysics.State.SUNK
	for e: Array in sim.drain_events():
		touched = touched or int(e[0]) == GolfPhysics.Ev.LIP
	_check(touched, "an off-centre putt over the cup sinks or lips out")

func _water() -> void:
	var h := GolfHole.build("w", {"green": [Rect2(0, 0, 1200, 400)], "water": [Rect2(500, 0, 100, 400)],
		"tee": [Vector2(100, 200), Vector2(1, 0)], "cup": Vector2(1100, 200)})
	var sim := GolfSim.new(h)
	sim.open = true
	var b := sim.add_ball(1)
	b.pos = Vector2(200, 200)
	b.last_rest = b.pos
	sim.shoot(1, 0.0, 0.6)
	_roll_until_rest(sim)
	_check(b.state == GolfPhysics.State.REST and b.pos.distance_to(Vector2(200, 200)) < 1.0 and b.strokes == 2,
		"a splash puts the ball back with a penalty (strokes %d at %s)" % [b.strokes, b.pos])
	# Knocked in by another ball: back, no penalty.
	var c := sim.add_ball(2)
	c.pos = Vector2(470, 200)
	c.last_rest = c.pos
	b.pos = Vector2(380, 200)
	sim.shoot(1, 0.0, 0.5)
	_roll_until_rest(sim)
	_check(c.strokes == 0 and c.state == GolfPhysics.State.REST and c.pos.distance_to(Vector2(470, 200)) < 30.0,
		"a ball knocked into the water comes back free (strokes %d at %s)" % [c.strokes, c.pos])

func _knock() -> void:
	var h := _flat_hole()
	var a := GolfPhysics.Ball.new()
	var b := GolfPhysics.Ball.new()
	a.pos = Vector2(300, 300)
	b.pos = Vector2(318, 303)
	a.state = GolfPhysics.State.ROLL
	a.vel = Vector2(600, 0)
	b.state = GolfPhysics.State.REST
	var before := a.vel + b.vel
	var s := GolfPhysics.knock(a, b)
	_check(s > 0.0, "a moving ball knocks a resting one")
	_check((a.vel + b.vel).distance_to(before) < 0.5, "momentum kept in a knock")
	_check(b.state == GolfPhysics.State.ROLL and b.vel.x > 300.0, "the struck ball rolls on")
	# Two resting balls touching stay put.
	a.vel = Vector2.ZERO
	b.vel = Vector2.ZERO
	a.state = GolfPhysics.State.REST
	b.state = GolfPhysics.State.REST
	b.pos = a.pos + Vector2(19.5, 0)
	GolfPhysics.knock(a, b)
	_check(a.vel == Vector2.ZERO and b.vel == Vector2.ZERO, "touching resting balls do not fly apart")
	_check(h != null, "")

func _pieces() -> void:
	var h := GolfCourses.build("under_pier")
	var sim := GolfSim.new(h)
	sim.open = true
	var b := sim.add_ball(1)
	b.pos = Vector2(300, 420)
	b.last_rest = b.pos
	sim.shoot(1, 0.0, 0.45)
	var through := false
	for _i in range(int(5.0 / GolfPhysics.DT)):
		sim.step_fixed()
		if b.pos.x > 610.0 and b.state == GolfPhysics.State.ROLL:
			through = true
			break
	_check(through, "a putt into a pipe comes out on the far pad (at %s state %d)" % [b.pos, b.state])
	h = GolfCourses.build("big_wheel")
	for fast in [true, false]:
		sim = GolfSim.new(h)
		sim.open = true
		b = sim.add_ball(1)
		b.pos = Vector2(300, 400)
		b.last_rest = b.pos
		sim.shoot(1, 0.0, 0.95 if fast else 0.3)
		var looped := false
		var failed := false
		for _i in range(int(6.0 / GolfPhysics.DT)):
			sim.step_fixed()
			for e: Array in sim.drain_events():
				looped = looped or int(e[0]) == GolfPhysics.Ev.LOOP
				failed = failed or int(e[0]) == GolfPhysics.Ev.LOOP_FAIL
		if fast:
			_check(looped and b.pos.x > 500.0, "a fast putt goes round the loop")
		else:
			_check(failed and b.pos.x < 500.0, "a slow putt rolls back out of the loop")
	h = GolfCourses.build("lagoon_leap")
	sim = GolfSim.new(h)
	sim.open = true
	b = sim.add_ball(1)
	b.pos = Vector2(200, 290)
	b.last_rest = b.pos
	sim.shoot(1, 0.0, 0.6)
	var jumped := false
	for _i in range(int(6.0 / GolfPhysics.DT)):
		sim.step_fixed()
		for e: Array in sim.drain_events():
			jumped = jumped or int(e[0]) == GolfPhysics.Ev.JUMP
	_check(jumped and b.pos.x > 600.0 and b.strokes == 1, "a hard putt leaps the lagoon (at %s, %d strokes)" % [b.pos, b.strokes])

func _limit() -> void:
	var h := _flat_hole()
	h.limit = 2
	var sim := GolfSim.new(h)
	sim.open = true
	var b := sim.add_ball(1)
	b.pos = Vector2(100, 100)
	sim.shoot(1, 0.0, 0.1)
	_roll_until_rest(sim)
	sim.shoot(1, 0.0, 0.1)
	_roll_until_rest(sim)
	_check(b.state == GolfPhysics.State.OUT and sim.score_of(1) == 3, "a ball out of strokes is picked up (score limit + 1)")
	_check(not sim.shoot(1, 0.0, 0.5), "no putt after the limit")

func _proto() -> void:
	var msgs := [
		[Proto.G_SHOT, 1, 2, 0.5, 0.7],
		[Proto.G_AIM, 3, 1.2, 0.4, 1],
		[Proto.G_LOOK, 2],
		[Proto.G_SNAP, 1, 2.0, 3.5, [[1, Vector2.ZERO, 0.0, 0, 1, 0.0, 0.0, 0]]],
		[Proto.G_FLOW, 1, 3.0, 0],
		[Proto.G_SETUP, {"hole": 0}],
		[Proto.G_EVENT, 3, 1, 2, Vector2.ONE, 4.0],
		[Proto.G_RESULTS, []],
	]
	for m: Array in msgs:
		_check(Proto.valid(m), "proto %d valid" % m[0])
	for k: int in [Proto.G_SHOT, Proto.G_AIM, Proto.G_LOOK]:
		_check(k in Proto.FROM_CLIENT, "kind %d is from clients" % k)
		var bytes := Proto.encode(msgs.filter(func(m: Array) -> bool: return m[0] == k)[0])
		_check(Proto.client_layout(bytes), "kind %d passes client_layout" % k)

## Bots play every hole: they must finish inside the time and the report
## shows how hard each hole is.
func _bot_holes(report: bool) -> void:
	var rows: Array = []
	var total_think := 0
	var total_tries := 0
	var total_putts := 0
	for cid: String in GolfCourses.ORDER:
		for hid: String in GolfCourses.course(cid).holes:
			var h := GolfCourses.build(hid)
			var field := GolfField.new(h)
			var per_skill: Array = []
			for skill in range(3):
				var strokes := 0
				var timeouts := 0
				var splashes := 0
				var longest := 0.0
				var runs := 3 if not report else 4
				for run in range(runs):
					var sim := GolfSim.new(h)
					sim.open = true
					var bots: Array = []
					for i in range(4):
						sim.add_ball(i + 1)
						bots.append(GolfBot.new(i + 1, skill, 1000 * run + 17 * i + skill + 1))
					var t := 0.0
					while t < h.time_limit and not sim.all_done():
						for bot: GolfBot in bots:
							var t0 := Time.get_ticks_usec()
							var shot := bot.think(sim, field, 1.0 / 60.0, 100000)
							total_think += Time.get_ticks_usec() - t0
							if not shot.is_empty():
								sim.shoot(bot.id, float(shot[0]), float(shot[1]))
								total_putts += 1
						sim.step(1.0 / 60.0)
						for e: Array in sim.drain_events():
							if int(e[0]) == GolfPhysics.Ev.SPLASH:
								splashes += 1
						t += 1.0 / 60.0
					longest = maxf(longest, t)
					if not sim.all_done():
						timeouts += 1
						sim.time_out()
					for bot: GolfBot in bots:
						strokes += sim.score_of(bot.id)
						total_tries += bot.tried
				per_skill.append([float(strokes) / (runs * 4), timeouts, splashes, longest])
				if not report:
					_check(timeouts == 0 or skill == 0, "%s: skill %d bots finish in time (%d timeouts)" % [hid, skill, timeouts])
			rows.append([hid, h.par, per_skill])
	print("[golf-report] hole          par   easy (to/spl/s)      normal               hard")
	for r: Array in rows:
		var parts := ""
		for s: Array in r[2]:
			parts += "  %4.2f (%d/%d/%2.0fs)" % [s[0], s[1], s[2], s[3]]
		print("[golf-report] %-13s %d %s" % [r[0], r[1], parts])
	if total_putts > 0:
		print("[golf-report] bot thinking: %.1f ms per putt, %.0f rolls per putt" % [total_think / 1000.0 / total_putts, float(total_tries) / total_putts])
