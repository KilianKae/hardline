extends SceneTree
## Keepline's simulation, headless (no scene, no network):
##   - geometry: the closest point on a brick or ward, chord directions
##   - sparks never tunnel through a ward, even at top speed
##   - a spark on a heart knocks the keep out and seals its corner
##   - catch and release: a held spark leaves where the player aims, faster;
##     a catch pressed just after the bounce still catches
##   - a ward blocks only from the front: a spark behind it flies out
##   - a power shot breaks through a brick; breach detection
##   - a remote ward's grace: a late report saves a spark, or it goes through
##   - power-ups: Wide Ward and Mend
##   - whole bot rounds for 2, 3 and 4 keeps at every skill: each ends with
##     one winner well before the hard cap, sparks stay in the courtyard,
##     bricks only ever disappear (except by Mend)
##   - the Keepline messages pass Proto's schema
## Exit code 1 on any failure.
##   $GODOT --headless --path . -s res://tests/keep_sim_test.gd

const DT := 1.0 / 60.0

var _fails := 0

func _init() -> void:
	_geometry()
	_no_tunnel()
	_knockout()
	_ghost_and_rush()
	_catch_release()
	_late_catch()
	_one_way()
	_pierce_and_breach()
	_grace()
	_powers()
	_variants_and_new_powers()
	_bot_rounds()
	_proto()
	print("[keep-test] %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))
	preload("res://tests/test_quit.gd").now(self, 1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		print("[keep-test] FAIL: " + what)

func _geometry() -> void:
	_check(KeepSim.brick_count() == 13, "13 bricks per keep (got %d)" % KeepSim.brick_count())
	var c := Vector2.ZERO
	# Inside the sector: the point itself (radially clamped).
	var q := KeepSim.sector_closest(c, 100, 120, 0.0, 0.5, Vector2.from_angle(0.25) * 110)
	_check(q.distance_to(Vector2.from_angle(0.25) * 110) < 0.01, "closest of an inside point is itself")
	# Beyond the outer radius: on the outer arc.
	q = KeepSim.sector_closest(c, 100, 120, 0.0, 0.5, Vector2.from_angle(0.25) * 200)
	_check(absf(q.length() - 120.0) < 0.01, "outer arc")
	# Past an edge: on the radial edge.
	q = KeepSim.sector_closest(c, 100, 120, 0.0, 0.5, Vector2(110, -30))
	_check(q.distance_to(Vector2(110, 0)) < 0.01, "radial edge (got %s)" % q)
	for i in range(4):
		var ch := KeepSim.chord(i)
		var a := KeepSim.corner(i) + Vector2.from_angle(KeepSim.base_angle(i)) * KeepSim.WARD_R
		var b := KeepSim.corner(i) + Vector2.from_angle(KeepSim.base_angle(i) + PI * 0.5) * KeepSim.WARD_R
		_check(ch.dot((b - a).normalized()) > 0.999, "chord %d points to the larger-angle end" % i)
		var h := KeepSim.heart_pos(i)
		_check(h.x > 0 and h.y > 0 and h.x < KeepSim.SIZE and h.y < KeepSim.SIZE, "heart %d inside" % i)

## Fire sparks at seat 0's ward from all over the courtyard at top speed:
## none may get behind it where the ward covers the track.
func _no_tunnel() -> void:
	var through := 0
	var shots := 0
	for k in range(60):
		var sim := KeepSim.new(1000 + k)
		sim.powerups = false
		sim.start_round([0, 2])
		sim.balls.clear()
		sim.time = KeepSim.SHRINK_AT - 1.0  # before the wards shrink (the shot is at top speed anyway)
		sim.running = true
		var s := sim.seats[0]
		s.off = lerpf(-sim.off_limit(0), sim.off_limit(0), (k % 7) / 6.0)
		var a := sim.ward_angle(0) + lerpf(-0.8, 0.8, (k % 5) / 4.0) * sim.ward_half(0)
		var target := Vector2.from_angle(a) * KeepSim.WARD_R
		var dev := lerpf(-0.6, 0.6, (k % 3) / 2.0)
		var from := target + Vector2.from_angle(a + dev) * 300.0
		if not Rect2(20, 20, KeepSim.SIZE - 40, KeepSim.SIZE - 40).has_point(from):
			from = target + Vector2.from_angle(a - dev) * 300.0  # start inside the courtyard
		var b := KeepSim.Ball.new()
		b.pos = from
		b.vel = (target - from).normalized() * KeepSim.BASE_SPEED * KeepSim.MAX_SPEED_MUL * KeepSim.RELEASE_BOOST * 1.1
		sim.balls.append(b)
		shots += 1
		var behind := false
		for f in range(90):
			sim._multi_done = 99  # no extra sparks
			sim.time = KeepSim.SHRINK_AT - 1.0
			sim.step(DT)
			if b.pos.length() < KeepSim.WARD_R - KeepSim.WARD_T:
				behind = true
				break
		if behind:
			through += 1
			print("[keep-test] tunnel: shot %d off %.3f aim %.3f from %s ward %.3f..%.3f at %s v %s" % [k, s.off, a, from, sim.ward_angle(0) - sim.ward_half(0), sim.ward_angle(0) + sim.ward_half(0), b.pos, b.vel])
	_check(through == 0, "no spark tunnels through a ward (%d of %d did)" % [through, shots])

func _knockout() -> void:
	var sim := KeepSim.new(7)
	sim.start_round([0, 1, 2])
	sim.balls.clear()
	sim.seats[1].bricks = 0
	var b := KeepSim.Ball.new()
	b.pos = KeepSim.heart_pos(1) + Vector2(0, 80)
	b.vel = Vector2(0, -400)
	b.last = 2
	sim.balls.append(b)
	sim.seats[1].off = sim.off_limit(1)  # ward out of the way
	for f in range(60):
		sim.step(DT)
	_check(not sim.seats[1].alive, "a spark on the heart knocks the keep out")
	_check(sim.seats[1].out_by == 2 and sim.seats[2].kos == 1, "the knock-out is credited to the last ward")
	_check(not sim.over and sim.alive_count() == 2, "two keeps left, round goes on")
	# The sealed corner bounces sparks back.
	sim.balls.clear()
	var b2 := KeepSim.Ball.new()
	b2.pos = KeepSim.corner(1) + Vector2.from_angle(KeepSim.mid_angle(1)) * 330.0
	b2.vel = -Vector2.from_angle(KeepSim.mid_angle(1)) * 500.0
	sim.balls.append(b2)
	for f in range(60):
		sim.step(DT)
	_check(b2.pos.distance_to(KeepSim.corner(1)) > KeepSim.WARD_R, "a sealed corner keeps sparks out")
	sim.seats[0].alive = false
	sim._check_end()
	_check(sim.over and sim.winner == 2, "last keep standing wins")

## A fallen person's ghost ward bounces a spark and steers it (b.last is
## theirs) but can't catch; a fallen bot's corner is plain stone. With
## every person out, `rush` starts the crumble at once.
func _ghost_and_rush() -> void:
	var sim := KeepSim.new(21)
	sim.powerups = false
	sim.start_round([0, 1, 2, 3])
	sim.balls.clear()
	sim.running = true
	var g := sim.seats[0]
	g.ghost = true
	g.alive = false
	g.bricks = 0
	g.hold = true
	var a := sim.ward_angle(0) + sim.ward_half(0) * 0.6
	var b := KeepSim.Ball.new()
	b.pos = KeepSim.corner(0) + Vector2.from_angle(a) * 330.0
	b.vel = -Vector2.from_angle(a) * 500.0
	b.last = 2
	sim.balls.append(b)
	for f in range(40):
		sim.step(DT)
	_check(b.last == 0 and b.held_by < 0, "a ghost ward bounces a spark as its own (and can't catch it): last %d held %d" % [b.last, b.held_by])
	_check(b.pos.distance_to(KeepSim.corner(0)) > KeepSim.WARD_R, "the spark stays out of the fallen corner")
	# A fallen bot: no ghost, the stone seal bounces it and it stays someone else's.
	var s3 := sim.seats[3]
	s3.alive = false
	s3.bricks = 0
	sim.balls.clear()
	var a3 := sim.ward_angle(3)
	var b3 := KeepSim.Ball.new()
	b3.pos = KeepSim.corner(3) + Vector2.from_angle(a3) * 330.0
	b3.vel = -Vector2.from_angle(a3) * 500.0
	b3.last = 2
	sim.balls.append(b3)
	for f in range(40):
		sim.step(DT)
	_check(b3.last == 2, "a fallen bot's corner has no ghost ward")
	# Rush: bricks crumble now, long before CRUMBLE_AT.
	var before := sim.seats[1].bricks
	sim.balls.clear()
	sim.rush = true
	for f in range(int(2.0 / DT)):
		sim._multi_done = 99
		sim.step(DT)
		sim.balls.clear()
	_check(sim.time < KeepSim.CRUMBLE_AT and KeepSim._bits(sim.seats[1].bricks) < KeepSim._bits(before), "with everyone out the keeps crumble at once (%d -> %d bricks at %.1fs)" % [KeepSim._bits(before), KeepSim._bits(sim.seats[1].bricks), sim.time])

func _catch_release() -> void:
	var sim := KeepSim.new(11)
	sim.powerups = false
	sim.start_round([0, 2])
	sim.balls.clear()
	var s := sim.seats[0]
	s.hold = true
	var a := sim.ward_angle(0)
	var b := KeepSim.Ball.new()
	b.pos = Vector2.from_angle(a) * 420.0
	b.vel = -Vector2.from_angle(a) * 420.0
	sim.balls.append(b)
	var caught := false
	for f in range(60):
		sim.step(DT)
		if b.held_by == 0:
			caught = true
			break
	_check(caught, "holding the catch button catches the spark")
	# Steer the aim, then let go.
	s.move = 1.0
	for f in range(20):
		sim.step(DT)
	_check(s.aim > 0.3, "moving while holding turns the aim (%.2f)" % s.aim)
	_check(absf(s.off) < 0.001, "the ward stays put while holding")
	var aim := s.aim
	s.hold = false
	s.move = 0.0
	sim.step(DT)
	_check(b.held_by < 0, "letting go releases")
	var radial := (b.pos - KeepSim.corner(0)).normalized()
	_check(absf(angle_difference(radial.angle(), b.vel.angle()) - aim) < 0.05, "the spark leaves along the aim")
	_check(b.vel.length() > sim.speed() * 1.1, "a release is a power shot")
	_check(s.catch_cd > 0.0, "catching has a cooldown")
	# Auto-release after HOLD_MAX.
	s.catch_cd = 0.0
	s.hold = true
	b.vel = -radial * 400.0
	b.pos = radial * 420.0
	for f in range(int((KeepSim.HOLD_MAX + 1.5) * 60.0)):
		sim.step(DT)
	_check(b.held_by < 0, "a held spark lets go by itself")

func _late_catch() -> void:
	var sim := KeepSim.new(12)
	sim.powerups = false
	sim.start_round([0, 2])
	sim.running = true
	sim.balls.clear()
	var s := sim.seats[0]
	var a := sim.ward_angle(0)
	var b := KeepSim.Ball.new()
	b.pos = Vector2.from_angle(a) * 330.0
	b.vel = -Vector2.from_angle(a) * 420.0
	sim.balls.append(b)
	var bounced := -1.0
	for f in range(60):
		sim.step(DT)
		if bounced < 0.0 and b.vel.dot(Vector2.from_angle(a)) > 0.0:
			bounced = sim.time
		if bounced >= 0.0 and sim.time - bounced > 0.08:
			break
	_check(bounced >= 0.0 and b.held_by < 0, "the spark bounced off the ward (not held)")
	s.hold = true
	sim.step(DT)
	_check(b.held_by == 0, "a catch pressed 0.08 s after the bounce still catches it")
	# Too late: no catch.
	var sim2 := KeepSim.new(13)
	sim2.powerups = false
	sim2.start_round([0, 2])
	sim2.running = true
	sim2.balls.clear()
	var b2 := KeepSim.Ball.new()
	b2.pos = Vector2.from_angle(a) * 330.0
	b2.vel = -Vector2.from_angle(a) * 420.0
	sim2.balls.append(b2)
	for f in range(int(0.2 / DT) + int(0.45 / DT)):
		sim2.step(DT)
	sim2.seats[0].hold = true
	sim2.step(DT)
	_check(b2.held_by < 0, "a catch pressed long after the bounce does not")

func _one_way() -> void:
	var sim := KeepSim.new(14)
	sim.powerups = false
	sim.start_round([0, 2])
	sim.running = true
	sim.balls.clear()
	var a := sim.ward_angle(0)
	var b := KeepSim.Ball.new()
	b.pos = Vector2.from_angle(a) * 215.0
	b.vel = Vector2.from_angle(a) * 420.0
	b.last = 2
	sim.balls.append(b)
	for f in range(30):
		sim.step(DT)
	_check(b.pos.length() > KeepSim.WARD_R + 40.0, "a spark behind a ward flies out through it (r %.0f)" % b.pos.length())
	_check(b.last == 2, "passing out through a ward does not change who hit it last")

func _pierce_and_breach() -> void:
	_check(not KeepSim.breached(KeepSim.full_bricks()), "a full keep is not breached")
	# Open a column: the middle brick of every ring.
	var open := KeepSim.full_bricks()
	for ring in range(KeepSim.RINGS.size()):
		open &= ~(1 << KeepSim.brick_bit(ring, int(KeepSim.RINGS[ring][2]) / 2))
	_check(KeepSim.breached(open), "a keep with a column cleared is breached")
	var one := KeepSim.full_bricks() & ~(1 << KeepSim.brick_bit(2, 3))
	_check(not KeepSim.breached(one), "one missing outer brick is no breach")
	# Hot sparks smash through one brick: a line with one brick left is open.
	var two := KeepSim.full_bricks()
	for ring in range(2):
		two &= ~(1 << KeepSim.brick_bit(ring, int(KeepSim.RINGS[ring][2]) / 2))
	_check(not KeepSim.breached(two) and KeepSim.breached(two, 1), "one brick left on a line: breached only once sparks burn hot")
	_check(not KeepSim.breached(one, 1), "one missing outer brick is no breach, hot or not")
	var sim := KeepSim.new(15)
	sim.powerups = false
	sim.start_round([0, 2])
	sim.running = true
	sim.balls.clear()
	sim.seats[0].off = sim.off_limit(0)  # ward out of the way
	var b := KeepSim.Ball.new()
	var dir := Vector2.from_angle(KeepSim.mid_angle(0) - 0.35)
	b.pos = dir * 300.0
	b.vel = -dir * 500.0
	b.pierce = 1
	b.last = 2
	sim.balls.append(b)
	for f in range(40):
		sim.step(DT)
	var lost := KeepSim.brick_count() - KeepSim._bits(sim.seats[0].bricks)
	_check(lost == 2, "a power shot breaks through one brick and smashes the next (%d lost)" % lost)
	_check(sim.seats[0].alive, "...and the heart stands")

## Seat 0 plays from far away: its ward reports come late, so a spark that
## slips past waits for them.
func _grace() -> void:
	for save in [true, false]:
		var sim := KeepSim.new(16)
		sim.powerups = false
		sim.start_round([0, 2])
		sim.running = true
		sim.balls.clear()
		var s := sim.seats[0]
		s.remote = true
		s.grace = 0.12
		s.off = sim.off_limit(0)
		var target := KeepSim.mid_angle(0) - 0.3
		var b := KeepSim.Ball.new()
		b.pos = Vector2.from_angle(target) * 360.0
		b.vel = -Vector2.from_angle(target) * 480.0
		b.last = 2
		sim.balls.append(b)
		var waited := 0.0
		var moved := false
		for f in range(90):
			sim.step(DT)
			if b.pend:
				waited += DT
				if save and waited > 0.05 and not moved:
					s.off = target - KeepSim.mid_angle(0)  # the late report
					moved = true
		var lost := KeepSim.brick_count() - KeepSim._bits(s.bricks)
		if save:
			_check(sim.saves == 1 and lost == 0, "a late report saves the spark (saves %d, bricks lost %d)" % [sim.saves, lost])
			_check(b.pos.length() > 320.0 and b.last == 0, "...and it bounces off as a ward hit")
		else:
			_check(waited > 0.1 and waited < 0.15, "a missed spark waits the grace at the ward line (%.2f s)" % waited)
			_check(sim.saves == 0 and lost >= 1, "...then goes through and smashes a brick (lost %d)" % lost)
	# No grace (local players, bots): never waits.
	var sim3 := KeepSim.new(17)
	sim3.powerups = false
	sim3.start_round([0, 2])
	sim3.running = true
	sim3.balls.clear()
	sim3.seats[0].off = sim3.off_limit(0)
	var b3 := KeepSim.Ball.new()
	b3.pos = Vector2.from_angle(KeepSim.mid_angle(0) - 0.3) * 360.0
	b3.vel = -Vector2.from_angle(KeepSim.mid_angle(0) - 0.3) * 480.0
	sim3.balls.append(b3)
	var ever := false
	for f in range(60):
		sim3.step(DT)
		ever = ever or b3.pend
	_check(not ever, "a ward without grace never holds a spark")

func _powers() -> void:
	var sim := KeepSim.new(5)
	sim.start_round([0, 2])
	var full := sim.ward_half(0)
	sim._grant(0, KeepSim.Power.WIDE)
	_check(sim.ward_half(0) > full * 1.4, "Wide Ward widens the ward")
	sim.seats[2].bricks = 0
	sim._grant(2, KeepSim.Power.MEND)
	_check(KeepSim._bits(sim.seats[2].bricks) == KeepSim.MEND_BRICKS, "Mend rebuilds bricks")
	# The orb goes to the last ward that touched the spark.
	sim.balls.clear()
	sim.orb_kind = KeepSim.Power.WIDE
	sim.orb_pos = Vector2(500, 500)
	sim.orb_left = 5.0
	sim.seats[2].wide = 0.0
	var b := KeepSim.Ball.new()
	b.pos = Vector2(440, 500)
	b.vel = Vector2(400, 0)
	b.last = 2
	sim.balls.append(b)
	for f in range(20):
		sim.step(DT)
	_check(sim.seats[2].wide > 0.0 and sim.orb_kind == -1, "a spark through the orb powers its last ward")

func _variants_and_new_powers() -> void:
	# Center Bumper Pillar bounces a spark aimed straight at the middle.
	var sp := KeepSim.new(31)
	sp.powerups = false
	sp.variant = KeepSim.Variant.PILLAR
	sp.start_round([0, 2])
	sp.balls.clear()
	var bp := KeepSim.Ball.new()
	bp.pos = Vector2(360, 500)
	bp.vel = Vector2(450, 0)
	sp.balls.append(bp)
	for f in range(30):
		sp.step(DT)
	_check(bp.vel.x < 0.0 and bp.pos.distance_to(Vector2(500, 500)) >= KeepSim.PILLAR_R + KeepSim.BALL_R - 0.5, "center pillar bounces sparks back")
	# Angled deflectors bounce a spark aimed at one.
	var sd := KeepSim.new(32)
	sd.powerups = false
	sd.variant = KeepSim.Variant.DEFLECTORS
	sd.start_round([0, 2])
	sd.balls.clear()
	var seg: Array = KeepSim.deflectors()[0]
	var mid_seg: Vector2 = (seg[0] + seg[1]) * 0.5
	var n_seg: Vector2 = (seg[1] - seg[0]).orthogonal().normalized()
	var bd := KeepSim.Ball.new()
	bd.pos = mid_seg + n_seg * 70.0
	bd.vel = -n_seg * 420.0
	sd.balls.append(bd)
	for f in range(25):
		sd.step(DT)
	_check(bd.vel.dot(n_seg) > 0.0, "angled deflector bounces sparks")
	# CURVE power-up bends spark trajectory after a ward hit.
	var sc := KeepSim.new(33)
	sc.powerups = false
	sc.start_round([0, 2])
	sc._grant(0, KeepSim.Power.CURVE)
	_check(sc.seats[0].curve > 0.0, "Curve power activates on seat")
	sc.balls.clear()
	var bc := KeepSim.Ball.new()
	var a0 := sc.ward_angle(0)
	bc.pos = Vector2.from_angle(a0) * 320.0
	bc.vel = -Vector2.from_angle(a0) * 420.0
	sc.balls.append(bc)
	var spun := false
	for f in range(35):
		sc.step(DT)
		if absf(bc.spin) > 0.2:
			spun = true
			break
	_check(spun, "Curve power imparts spin on ward bounce")
	# SPLIT power-up duplicates a live spark.
	var ss := KeepSim.new(34)
	ss.powerups = false
	ss.start_round([0, 2])
	ss.balls.clear()
	var bs := KeepSim.Ball.new()
	bs.id = 1
	bs.pos = Vector2(500, 500)
	bs.vel = Vector2(400, 0)
	bs.last = 0
	ss.balls.append(bs)
	ss._grant(0, KeepSim.Power.SPLIT, bs)
	_check(ss.balls.size() == 2, "Split power-up creates a second spark (got %d)" % ss.balls.size())

## Bot-only rounds: they end, with a winner, in a sensible time.
func _bot_rounds() -> void:
	var layouts := {2: [0, 2], 3: [0, 1, 2], 4: [0, 1, 2, 3]}
	for n: int in [2, 3, 4]:
		for skill in range(3):
			var times: Array = []
			var catches := 0
			var powers := 0
			var max_t := 0.0
			for r in range(10):
				var sim := KeepSim.new(r * 31 + n * 7 + skill + 1)
				sim.start_round(layouts[n])
				var bots: Array = []
				for i: int in layouts[n]:
					bots.append(KeepBot.new(i, skill, r * 13 + i + 1))
				var prev := {}
				for i: int in layouts[n]:
					prev[i] = sim.seats[i].bricks
				var t := 0.0
				while not sim.over and t < KeepSim.HARD_CAP + 5.0:
					for bot: KeepBot in bots:
						bot.think(sim, DT)
					sim.step(DT)
					t += DT
					for ev: Array in sim.drain_events():
						if ev[0] == KeepSim.Ev.CATCH:
							catches += 1
						elif ev[0] == KeepSim.Ev.POWER:
							powers += 1
							if ev[2] == KeepSim.Power.MEND:
								prev[int(ev[1])] = sim.seats[int(ev[1])].bricks
					for b: KeepSim.Ball in sim.balls:
						if b.pos.x < 0 or b.pos.y < 0 or b.pos.x > KeepSim.SIZE or b.pos.y > KeepSim.SIZE:
							_check(false, "spark %d left the courtyard at %s" % [b.id, b.pos])
							sim.over = true
					for i: int in layouts[n]:
						var now := sim.seats[i].bricks
						if now & ~int(prev[i]) != 0:
							_check(false, "bricks grew back without Mend")
						prev[i] = now
				_check(sim.over and sim.winner >= 0, "%d keeps, skill %d, round %d ends with a winner" % [n, skill, r])
				times.append(sim.time)
				max_t = maxf(max_t, sim.time)
			var mean := 0.0
			for x: float in times:
				mean += x
			mean /= times.size()
			print("[keep-test] %d keeps, skill %d: rounds mean %.1fs, max %.1fs, catches %d, powers %d" % [n, skill, mean, max_t, catches, powers])
			_check(mean > 20.0 and mean < 150.0, "%d keeps skill %d: mean round %.1fs within 20-150 s" % [n, skill, mean])
			_check(max_t < KeepSim.HARD_CAP, "%d keeps skill %d: no round hits the hard cap" % [n, skill])

func _proto() -> void:
	var msgs := [
		[Proto.K_STATE, 3, 0.25, -1.0, 1],
		[Proto.K_LOOK, 2],
		[Proto.K_SNAP, 9, 12.5, [[0.1, 7, 3, 1.0]], [[1, Vector2(1, 2), Vector2(3, 4), 0, -1, 0.0]], [-1, Vector2.ZERO, 0.0], 4.0],
		[Proto.K_FLOW, 2, 3.0],
		[Proto.K_SETUP, {"round": 1}],
		[Proto.K_EVENT, 2, 0, 5, Vector2(10, 10), 3.5],
		[Proto.K_RESULTS, []],
	]
	for m: Array in msgs:
		_check(Proto.valid(m), "proto: kind %d passes the schema" % m[0])
		var back: Variant = Proto.decode(Proto.encode(m))
		_check(Proto.valid(back), "proto: kind %d survives encoding" % m[0])
	for k: int in [Proto.K_STATE, Proto.K_LOOK]:
		_check(k in Proto.FROM_CLIENT, "proto: kind %d is a client message" % k)
	_check(Proto.client_layout(Proto.encode(msgs[0])), "proto: K_STATE has a client layout")
