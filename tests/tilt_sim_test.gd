extends SceneTree
## Tiltline offline checks (no window, no network):
##   $GODOT --headless --path . -s res://tests/tilt_sim_test.gd
## 1. Boards: seeds 1..40 x boards 1..6 build the same layout twice, keep
##    holes apart and inside the playfield, and every target is reachable.
## 2. Physics: a level rod holds the ball still; a tilted one rolls it
##    downhill at about 5/7 g sin(theta); walls bounce it back.
## 3. Bots: each skill plays a few seeded games; they must sink targets.
## Exit code 1 on any failure.

var fails := 0

func _init() -> void:
	_boards()
	_physics()
	_bots()
	print("[tilt-test] %s" % ("OK" if fails == 0 else "%d FAILURES" % fails))
	quit(1 if fails > 0 else 0)

func _fail(text: String) -> void:
	fails += 1
	print("[tilt-test] FAIL: " + text)

func _boards() -> void:
	var t0 := Time.get_ticks_msec()
	var cleared := 0
	var holes := 0
	var n := 0
	for s in range(1, 41):
		for b in range(1, 7):
			var a := TiltBoard.make(s, b)
			var a2 := TiltBoard.make(s, b)
			n += 1
			holes += a.holes.size()
			cleared += a.cleared
			if a.holes != a2.holes:
				_fail("seed %d board %d is not deterministic" % [s, b])
			for i in range(a.holes.size()):
				var h := a.holes[i]
				if h.x < 0.02 or h.x > TiltSim.W - 0.02 or h.y < 0.1 or h.y > TiltSim.H - 0.02:
					_fail("seed %d board %d: hole %d outside the playfield at %s" % [s, b, i, h])
				for j in range(i + 1, a.holes.size()):
					if h.distance_to(a.holes[j]) < 0.05:
						_fail("seed %d board %d: holes %d and %d overlap" % [s, b, i, j])
			var mm := a.holes_mm()
			var rads := a.rads_mm()
			for k in range(TiltBoard.TARGETS):
				if not TiltBoard.reach(mm, rads, k).ok:
					_fail("seed %d board %d: target %d unreachable" % [s, b, k + 1])
	print("[tilt-test] boards: %d built, %.1f holes each, %d plain holes taken out for reachability, %.1f ms each" % [
		n, float(holes) / n, cleared, float(Time.get_ticks_msec() - t0) / n])

func _physics() -> void:
	var sim := TiltSim.new(3)
	sim.reset(3)
	# At the bottom (no holes there): the fed ball rolls in and stops.
	for i in range(480):
		sim.step(1.0 / 60.0, 0.0, 0.0)
	var u0 := sim.u
	for i in range(120):
		sim.step(1.0 / 60.0, 0.0, 0.0)
	if absf(sim.u - u0) > 0.0005:
		_fail("a level rod does not hold the ball (moved %.4f m)" % absf(sim.u - u0))
	# Tilt: raise the left end a little, then let it roll right.
	sim.u = 0.1
	sim.vs = 0.0
	sim.left = TiltSim.BAR_MIN + 0.04
	sim.right = TiltSim.BAR_MIN
	var s := TiltSim.slope_sin(sim.left, sim.right)
	var expect := -TiltSim.ROLL * TiltSim.G_PLANE * s
	var t := 0.25
	for i in range(int(t * 240.0)):
		sim._tick(TiltSim.STEP, 0.0, 0.0)
	var a := sim.vs / t
	if absf(a - expect) > expect * 0.15:
		_fail("rolling acceleration %.3f m/s2, expected about %.3f" % [a, expect])
	print("[tilt-test] physics: rolling %.3f m/s2 on a %.1f deg rod (5/7 g sin = %.3f)" % [a, rad_to_deg(asin(absf(s))), expect])
	for i in range(240 * 3):
		sim._tick(TiltSim.STEP, 0.0, 0.0)
	var walls := 0
	for e: Array in sim.events:
		if e[0] == "wall":
			walls += 1
	if walls == 0:
		_fail("the ball never reached the wall")
	if sim.u > TiltSim.W - TiltSim.BALL_R + 0.0001:
		_fail("the ball went through the wall")

func _bots() -> void:
	for skill in range(3):
		var targets := 0
		var misses := 0
		var boards := 0
		var time := 0.0
		var games := 4
		for g in range(games):
			var sim := TiltSim.new(100 + g)
			sim.reset(100 + g)
			var bot := TiltBot.new(sim, skill, 1000 + g * 7 + skill)
			var dt := 1.0 / 60.0
			var t := 0.0
			while t < 360.0 and sim.ball != TiltSim.Ball.OVER:
				var inp := bot.update(dt)
				sim.step(dt, inp.x, inp.y)
				t += dt
				for e: Array in sim.events:
					match str(e[0]):
						"target": targets += 1
						"miss": misses += 1
						"clear": boards += 1
				sim.events.clear()
			time += t
		print("[tilt-test] bot skill %d: %d targets, %d misses, %d boards cleared in %.0f s over %d games (%.1f s a target)" % [
			skill, targets, misses, boards, time, games, time / maxf(1.0, targets)])
		if targets < games * 3:
			_fail("bot skill %d sank only %d targets in %d games" % [skill, targets, games])
