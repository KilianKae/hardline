extends SceneTree
## Tiltline offline checks (no window, no network):
##   $GODOT --headless --path . -s res://tests/tilt_sim_test.gd
## 1. Boards: seeds 1..40 x boards 1..6 build the same layout twice, keep
##    holes apart and inside the playfield, and every target is reachable.
## 2. Physics: a level rod holds the ball still; a tilted one rolls it
##    downhill at about 5/7 g sin(theta); walls bounce it back.
## 3. Rims, motors, bonus: no pull before the ball is over a hole, a pull
##    toward it once it is; a key tap moves a rod end about a centimetre and
##    the rod stops at once; the bonus waits while a ball is returned.
## 4. Boards get harder: more and bigger holes, wider swings.
## 5. Bots: each skill plays a few seeded games; they must sink targets, and
##    the hard bot must not hang where it once did (seed 505, star 1).
## 6. Generator 2: every target has a route with room_mm() of room, boards
##    land in their difficulty band, all six styles show up in a game, the
##    geometry hash is stable and tells seeds and generators apart, the
##    classic set (generator 1) still builds the round-1 boards, and a
##    prefetched board equals one built on the spot.
## 7. Hands: the keyboard and pad human models
##    (TiltHuman: a reaction time, ten looks a second) clear board 1.
## Exit code 1 on any failure.

var fails := 0

func _init() -> void:
	_boards()
	_physics()
	_rims()
	_motors()
	_bonus()
	_jolts()
	_curve()
	_bots()
	_generator()
	_humans()
	print("[tilt-test] %s" % ("OK" if fails == 0 else "%d FAILURES" % fails))
	preload("res://tests/test_quit.gd").now(self, 1 if fails > 0 else 0)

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
			var a2 := TiltBoard.build(s, b)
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
					# Walls of holes sit WALL_MM rim to rim (a little jitter): any
					# closer and the wood between them would be too thin to make.
					if h.distance_to(a.holes[j]) - a.radius(i) - a.radius(j) < 0.006:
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

## A sim with one plain hole of radius r just above the ball, the rod level.
func _rim_sim(r_mm: int, gap_mm: float) -> TiltSim:
	var sim := TiltSim.new(3)
	sim.reset(3)
	var b := TiltBoard.new()
	b.holes = PackedVector2Array([Vector2(0.3, 0.5)])
	b.kinds = PackedInt32Array([0])
	b.radii = PackedFloat32Array([r_mm * 0.001])
	sim.board = b
	sim.target = 1
	sim.left = 0.3
	sim.right = 0.3
	# Ball centre `gap_mm` from the rim, to the hole's left at the same height.
	var cy := 0.3 + TiltSim.BALL_R + TiltSim.ROD_R
	b.holes[0] = Vector2(0.3, cy)
	sim.u = 0.3 - (r_mm + gap_mm) * 0.001
	sim.vs = 0.0
	return sim

func _rims() -> void:
	# Outside the rim (1 mm short of it): nothing pulls, the ball stays.
	var s1 := _rim_sim(19, 1.0)
	for i in range(240):
		s1._tick(TiltSim.STEP, 0.0, 0.0)
	if s1.ball != TiltSim.Ball.ON_BAR or absf(s1.u - (0.3 - 0.020)) > 0.0003:
		_fail("a ball 1 mm outside a rim moved (u %.4f, state %d)" % [s1.u, s1.ball])
	# Just over the rim: tipped in, it is drawn toward the hole and drops.
	var s2 := _rim_sim(19, -1.0)
	var dropped := false
	for i in range(480):
		s2._tick(TiltSim.STEP, 0.0, 0.0)
		if s2.ball != TiltSim.Ball.ON_BAR:
			dropped = true
			break
	if not dropped:
		_fail("a ball 1 mm inside a rim did not drop (u %.4f)" % s2.u)
	# The pull is the rim geometry's: weak enough that a 2° slope away wins.
	# (Tilted about the ball, so it stays at the hole's height, and away
	# from the hole: the left end lower.)
	var s3 := _rim_sim(19, -0.4)
	var d := TiltSim.W * tan(deg_to_rad(2.0))
	s3.left = 0.3 - d * s3.u / TiltSim.W
	s3.right = s3.left + d
	var escaped := false
	for i in range(480):
		s3._tick(TiltSim.STEP, 0.0, 0.0)
		if s3.u < 0.3 - 0.026:
			escaped = true
			break
	if not escaped or s3.ball != TiltSim.Ball.ON_BAR:
		_fail("a 2° slope could not roll a ball off a rim it barely touched")
	print("[tilt-test] rims: no pull outside, drops 1 mm inside, a 2° slope rolls it off the edge")

func _motors() -> void:
	var sim := TiltSim.new(3)
	sim.reset(3)
	var l0 := sim.left
	var t := 0.0
	while t < 0.6:
		sim._tick(TiltSim.STEP, 1.0 if t < 0.06 else 0.0, 0.0)
		t += TiltSim.STEP
	var moved := (sim.left - l0) * 1000.0
	if moved < 6.0 or moved > 12.0:
		_fail("a 60 ms tap moved the rod end %.1f mm (want 6-12)" % moved)
	print("[tilt-test] motors: a 60 ms tap moves an end %.1f mm" % moved)

## A rival's jolt kicks a ball on the rod at jolt_speed and nothing else;
## board 1's style is spread over its four (audit 3: 3 in 4 were two styles).
func _jolts() -> void:
	var sim := TiltSim.new(3)
	sim.reset(3)
	sim.left = TiltSim.BAR_MIN
	sim.right = TiltSim.BAR_MIN
	sim.vs = 0.0
	if not sim.jolt(1.0) or absf(sim.vs - TiltSim.jolt_speed) > 1e-6:
		_fail("a jolt on the rod did not kick the ball at %.2f m/s" % TiltSim.jolt_speed)
	sim.ball = TiltSim.Ball.RETURNING
	if sim.jolt(-1.0):
		_fail("a jolt kicked a ball that was being returned")
	var count := [0, 0, 0, 0, 0, 0]
	for sd in range(1, 241):
		count[TiltBoard.first_style(sd)] += 1
	for st: int in TiltBoard.FIRST_STYLES:
		if count[st] < 40 or count[st] > 80:
			_fail("board 1 was style %d on %d of 240 seeds (want 40-80)" % [st, count[st]])
	print("[tilt-test] jolts: a %.2f m/s kick on the rod; board 1 styles over 240 seeds %s" % [TiltSim.jolt_speed, str(count)])

func _bonus() -> void:
	var sim := TiltSim.new(3)
	sim.reset(3)
	sim.ball = TiltSim.Ball.RETURNING
	sim.return_t = 0.0
	sim.left = 0.5
	sim.right = 0.5
	var b0 := sim.bonus
	for i in range(240):
		sim._tick(TiltSim.STEP, 0.0, 0.0)
	if sim.bonus != b0:
		_fail("the bonus drained while the ball was being returned")
	# On the rod at the bottom, below every hole (wherever this seed's board
	# puts them), so the ball can't drop in during the second.
	sim.ball = TiltSim.Ball.ON_BAR
	sim.left = TiltSim.BAR_MIN
	sim.right = TiltSim.BAR_MIN
	sim.u = TiltSim.W * 0.5
	sim.vs = 0.0
	for i in range(240):
		sim._tick(TiltSim.STEP, 0.0, 0.0)
	if absf((b0 - sim.bonus) - TiltSim.BONUS_DRAIN) > 1.0:
		_fail("the bonus drained %.1f in a second on the rod" % (b0 - sim.bonus))
	if TiltSim.bonus_start(10) <= TiltSim.bonus_start(1):
		_fail("star 10's bonus is no bigger than star 1's")

func _curve() -> void:
	var big := [0, 0]
	var count := [0, 0]
	for s in range(1, 21):
		for j in range(2):
			var b := TiltBoard.make(s, 1 if j == 0 else 6)
			count[j] += b.holes.size()
			for r: float in b.radii:
				if r > 0.0205:
					big[j] += 1
	if count[1] <= count[0] or big[1] <= big[0] * 2:
		_fail("board 6 is not denser than board 1 (%d vs %d holes, %d vs %d big)" % [count[1], count[0], big[1], big[0]])
	print("[tilt-test] boards 1 vs 6: %.1f vs %.1f holes, %.1f vs %.1f big ones" % [count[0] / 20.0, count[1] / 20.0, big[0] / 20.0, big[1] / 20.0])

func _bots() -> void:
	# The hard bot once rocked the ball beside the left wall for ever here.
	var hs := TiltSim.new(505)
	hs.reset(505)
	var hb := TiltBot.new(hs, 2, 82)
	var ht := 0.0
	var sank := false
	while ht < 60.0 and not sank:
		var hi := hb.update(1.0 / 60.0)
		hs.step(1.0 / 60.0, hi.x, hi.y)
		ht += 1.0 / 60.0
		for e: Array in hs.events:
			if e[0] == "target" or e[0] == "miss":
				sank = true
		hs.events.clear()
	if not sank:
		_fail("the hard bot hung on seed 505 star 1 (ball at %s)" % hs.ball_pos())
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

func _generator() -> void:
	var t0 := Time.get_ticks_msec()
	var n := 0
	var out_of_band := 0
	var hashes := {}
	for s in range(1, 31):
		var styles := {}
		for b in range(1, 7):
			var a := TiltBoard.make(s, b)
			n += 1
			styles[a.style] = true
			hashes[a.geo_hash()] = true
			if a.geo_hash() != TiltBoard.build(s, b).geo_hash():
				_fail("seed %d board %d: geometry hash changes between builds" % [s, b])
			var mm := a.holes_mm()
			var rads := a.rads_mm()
			if TiltBoard.count_reached(mm, rads, TiltBoard.room_mm(b), TiltBoard.VGRID) < TiltBoard.TARGETS:
				_fail("seed %d board %d: a target has no route with %d mm of room" % [s, b, TiltBoard.room_mm(b)])
			var band := TiltBoard.band_for(b)
			if a.tight < band.x or a.tight > band.y:
				out_of_band += 1
			if a.holes.size() > TiltBoard.MAX_HOLES:
				_fail("seed %d board %d: %d holes, the shader holds %d" % [s, b, a.holes.size(), TiltBoard.MAX_HOLES])
		if styles.size() != TiltBoard.STYLES.size():
			_fail("seed %d: only %d styles in boards 1-6" % [s, styles.size()])
		if TiltBoard.make(s, 1).style in [3, 5]:
			_fail("seed %d: board 1 is one of the busy styles" % s)
	if hashes.size() != n:
		_fail("only %d different boards in %d" % [hashes.size(), n])
	if out_of_band > n / 10:
		_fail("%d of %d boards outside their band" % [out_of_band, n])
	# Classic: generator 1, unchanged since round 1 (these hashes are its boards).
	var classic := {1: "ec7883b8", 2: "fe8bd4fd", 3: "5837ab80", TiltBoard.CLASSIC_SEED: "d74ee73a"}
	for s: int in classic:
		var h := TiltBoard.build(s, 1, 1).geo_hex()
		if h != classic[s]:
			_fail("classic seed %d board 1 moved: hash %s, was %s" % [s, h, classic[s]])
	if TiltBoard.build(7, 1, 1).geo_hash() == TiltBoard.build(7, 1, 2).geo_hash():
		_fail("generators 1 and 2 build the same board")
	# A board built on a worker thread is the same board.
	TiltBoard.prefetch(777001, 3)
	var pre := TiltBoard.make(777001, 3)
	if pre.geo_hash() != TiltBoard.build(777001, 3).geo_hash():
		_fail("a prefetched board differs from one built on the spot")
	print("[tilt-test] generator 2: %d boards, %d outside their band, all styles in every game, %.1f ms each" % [
		n, out_of_band, float(Time.get_ticks_msec() - t0) / n])

## Board 1 is for newcomers: a keyboard and a pad human must clear it.
func _humans() -> void:
	for kind in [TiltHuman.Kind.KEYS, TiltHuman.Kind.PAD]:
		var stars := 0
		var misses := 0
		var secs := 0.0
		for s in [3, 4]:
			var sim := TiltSim.new(s)
			sim.reset(s)
			sim.balls = 99
			var hands := TiltHuman.new(sim, kind, s)
			var t := 0.0
			var done := false
			while t < 420.0 and not done:
				var inp := hands.update(1.0 / 60.0)
				if kind == TiltHuman.Kind.KEYS:
					inp = hands.machine_drive(sim)
				sim.step(1.0 / 60.0, inp.x, inp.y)
				t += 1.0 / 60.0
				for e: Array in sim.events:
					match str(e[0]):
						"target": stars += 1
						"miss": misses += 1
						"clear": done = true
				sim.events.clear()
			secs += t
			if not done:
				_fail("%s human: seed %d board 1 not cleared in 420 s" % ["keys" if kind == TiltHuman.Kind.KEYS else "pad", s])
		var who := "keys" if kind == TiltHuman.Kind.KEYS else "pad"
		if misses > 12:
			_fail("%s human: %d misses over two board 1s" % [who, misses])
		print("[tilt-test] %s human: %d stars, %d misses, %.0f s over two board 1s" % [who, stars, misses, secs])
