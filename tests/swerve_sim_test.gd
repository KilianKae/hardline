extends SceneTree
## Swerveline's rules, headless and without the network:
##
##   $GODOT --headless --path . -s res://tests/swerve_sim_test.gd
##
## Arenas (every generated arena is fair from every start spot, for 2-8
## players; descriptions rebuild the same geometry), collisions (walls,
## obstacles, rivals' trails, your own trail, a head-on meeting is a draw),
## gaps (a head passes through one, and not beside it), every power-up,
## scoring (a point per rival out before you; the match needs the target and
## a 2-point lead), the mirror a client builds from SW_TRAIL pieces matches
## the host's grid, a round replays the same from the same seed, and bots
## differ easy -> hard; cut-offs (your trail takes a rival out: a bonus)
## and spirits (out heads steer on and lay short walls, never on a head).
## Prints `[swerve-test] OK ...` lines, one
## `[swerve-test] all N passed` and quits with 1 on any failure.

const Quit = preload("res://tests/test_quit.gd")

var _fails := 0
var _passes := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, what: String) -> void:
	if ok:
		_passes += 1
		print("[swerve-test] OK   %s" % what)
	else:
		_fails += 1
		print("[swerve-test] FAIL %s" % what)

## An open box arena with no obstacles, heads placed by hand.
func _box(n: int, size := Vector2(800, 500)) -> SwerveArena:
	var a := SwerveArena.generate(1, n)
	a.shape = SwerveArena.Shape.RECT
	a.size = size
	a.corner = 0.0
	a.obstacles = []
	return a

func _sim(n: int, size := Vector2(800, 500)) -> SwerveSim:
	var sim := SwerveSim.new()
	sim.start(_box(n, size), range(n), 5)
	sim.orbs_on = false
	sim.spirits_on = false   # spirits only where a test asks
	for h in sim.heads:
		h.gap_at = 1e9   # no gaps unless a test asks
	return sim

func _place(h: SwerveSim.Head, p: Vector2, ang: float) -> void:
	h.pos = p
	h.ang = ang

func _run_until(sim: SwerveSim, turns: Dictionary, max_ticks: int, stop: Callable) -> int:
	for i in range(max_ticks):
		sim.step(turns)
		if stop.call():
			return i + 1
	return -1

func _trail_cells(sim: SwerveSim) -> int:
	var n := 0
	for i in range(sim.occ.size()):
		var v := sim.occ[i]
		if v > 0 and v < SwerveSim.OUT:
			n += 1
	return n

func _run() -> void:
	var t0 := Time.get_ticks_msec()
	_arenas()
	_walls()
	_trails()
	_hitbox()
	_gaps()
	_orbs()
	_scoring()
	_cuts()
	_spirits()
	_mirror()
	_determinism()
	_bots()
	print("[swerve-test] all %d passed" % _passes if _fails == 0 else "[swerve-test] %d of %d FAILED" % [_fails, _fails + _passes])
	print("[swerve-test] took %d ms" % (Time.get_ticks_msec() - t0))
	Quit.now(self, 1 if _fails > 0 else 0)

# --- Cut-offs and spirits ---------------------------------------------------------------------

func _cuts() -> void:
	# 0 lays a wall along y=250; 1 drives into it: 0 cut it off.
	var sim := _sim(3)
	_place(sim.heads[0], Vector2(100, 250), 0.0)
	_place(sim.heads[1], Vector2(400, 480), -PI * 0.5)
	_place(sim.heads[2], Vector2(700, 60), PI)
	sim.heads[1].alive = false
	sim.heads[2].alive = false
	_run_until(sim, {}, 300, func() -> bool: return sim.heads[0].pos.x > 700.0)
	sim.heads[0].alive = false
	sim.heads[1].alive = true
	var cut_seen := false
	for i in range(300):
		sim.step({})
		for e: Array in sim.events:
			if int(e[0]) == SwerveSim.Ev.CUT and int(e[1]) == 0 and int(e[2]) == 1:
				cut_seen = true
		if not sim.heads[1].alive:
			break
	_check(cut_seen and sim.heads[0].cuts == 1 and sim.heads[0].points == SwerveSim.CUT_BONUS,
		"running into a rival's trail is a CUT OFF: +%d to the trail's owner (%d points)" % [SwerveSim.CUT_BONUS, sim.heads[0].points])
	# Your own trail and the wall are nobody's cut.
	var s2 := _sim(2)
	_place(s2.heads[0], Vector2(400, 250), 0.0)
	_place(s2.heads[1], Vector2(200, 100), PI)
	_run_until(s2, {0: 1.0}, 600, func() -> bool: return not s2.heads[0].alive and not s2.heads[1].alive)
	_check(s2.heads[0].cuts == 0 and s2.heads[1].cuts == 0, "crashing into the wall or your own trail is nobody's cut-off")

func _spirits() -> void:
	var sim := _sim(3)
	sim.spirits_on = true
	_place(sim.heads[0], Vector2(760, 250), 0.0)
	_place(sim.heads[1], Vector2(100, 100), 0.0)
	_place(sim.heads[2], Vector2(100, 400), 0.0)
	_run_until(sim, {}, 120, func() -> bool: return not sim.heads[0].alive)
	var out_at := sim.tick
	var crash_pos := sim.heads[0].pos
	_run_until(sim, {}, 200, func() -> bool: return sim.heads[0].spirit)
	_check(sim.heads[0].spirit and absf((sim.tick - out_at) * SwerveSim.DT - SwerveSim.SPIRIT_AFTER) < 0.05,
		"a head that's out comes back as a spirit %.1f s later" % ((sim.tick - out_at) * SwerveSim.DT))
	_run_until(sim, {0: 0.4}, 60, func() -> bool: return false)
	_check(sim.heads[0].pos.distance_to(crash_pos) > 20.0 and not sim.heads[0].alive and sim.alive_count() == 2,
		"a spirit steers on (%.0f from its crash) and isn't in the round" % sim.heads[0].pos.distance_to(crash_pos))
	# It lays short walls every BURST_EVERY s, never next to a head still going.
	var laid := 0
	var near := 0
	var bursts := 0
	for i in range(int(SwerveSim.BURST_EVERY * 60.0 * 2.2)):
		var before := _trail_cells(sim)
		sim.step({0: 0.35})
		for e: Array in sim.events:
			if int(e[0]) == SwerveSim.Ev.BURST:
				bursts += 1
		if _trail_cells(sim) > before and sim.heads[0].burst_left > 0.0:
			laid += 1
			for o in sim.heads:
				if o.alive and o.pos.distance_to(sim.heads[0].pos) < SwerveSim.BURST_SAFE:
					near += 1
	_check(bursts >= 2 and laid > 10, "a spirit lays a short wall every %.1f s (%d bursts, laid on %d ticks)" % [SwerveSim.BURST_EVERY, bursts, laid])
	_check(near == 0, "a spirit never lays a wall within %.0f of a head still going" % SwerveSim.BURST_SAFE)
	# A rival running into a spirit's wall: a cut-off from beyond, the point to the spirit.
	var s2 := _sim(3)
	s2.spirits_on = true
	_place(s2.heads[2], Vector2(700, 450), PI)
	s2.heads[0].alive = false
	s2.heads[0].spirit = true
	s2.heads[0].crash_tick = 0
	s2.heads[0].burst_next = 0.01
	_place(s2.heads[0], Vector2(300, 200), 0.0)
	_place(s2.heads[1], Vector2(320, 480), -PI * 0.5)
	s2.heads[1].alive = false
	s2.heads[1].gone = true
	_run_until(s2, {}, 40, func() -> bool: return false)
	s2.heads[1].gone = false
	s2.heads[1].alive = true
	s2.heads[1].crash_tick = -1
	var by := -9
	for i in range(400):
		s2.step({})
		if not s2.heads[1].alive:
			by = s2.heads[1].crash_by
			break
	_check(by == 0 and s2.heads[0].cuts == 1 and s2.heads[0].points >= SwerveSim.CUT_BONUS,
		"a rival running into a spirit's wall is cut off by it (+%d to the spirit)" % SwerveSim.CUT_BONUS)
	# Left alone (nobody steering it), a spirit lays nothing and never charges:
	# an idle couch spirit can't score. It wakes as soon as it's steered.
	var s4 := _sim(3)
	s4.spirits_on = true
	_place(s4.heads[0], Vector2(760, 250), 0.0)
	_place(s4.heads[1], Vector2(100, 100), 0.0)
	_place(s4.heads[2], Vector2(100, 400), 0.0)
	_run_until(s4, {}, 200, func() -> bool: return s4.heads[0].spirit)
	var idle_laid := 0
	var idle_shown := true
	for i in range(int(SwerveSim.BURST_EVERY * 60.0 * 3.0)):
		var before := _trail_cells(s4)
		s4.step({})
		if s4.heads[0].spirit and _trail_cells(s4) > before and s4.heads[0].burst_left > 0.0:
			idle_laid += 1
		if s4.heads[0].spirit and not SwerveSim.spirit_idle(s4.burst_state(s4.heads[0])):
			idle_shown = false
	_check(idle_laid == 0 and idle_shown, "a spirit nobody steers lays no wall and shows as idle (%d ticks laid)" % idle_laid)
	var woke := 0
	for i in range(int(SwerveSim.BURST_EVERY * 60.0 * 1.5)):
		var before := _trail_cells(s4)
		s4.step({0: 0.3})
		if _trail_cells(s4) > before and s4.heads[0].burst_left > 0.0:
			woke += 1
	var dashed := false
	for st in s4.strokes:
		if st.slot == 0 and st.spirit:
			dashed = true
	_check(woke > 5 and dashed, "steered again, it lays its walls (%d ticks), marked as a spirit's" % woke)
	# The mark goes over the wire: a client draws the same wall dashed.
	var far := SwerveSim.new()
	far.start(s4.arena, [0, 1, 2], 1)
	var sent_ok := false
	for st in s4.strokes:
		if st.slot == 0 and st.spirit:
			far.apply_piece([st.slot, st.no, 0, st.pts, st.ticks, st.width, st.closed, st.spirit])
	for st in far.strokes:
		if st.spirit:
			sent_ok = true
	_check(sent_ok, "a spirit's wall reaches a client marked as a spirit's")
	# A head whose player left is no spirit.
	var s3 := _sim(2)
	s3.spirits_on = true
	s3.heads[0].alive = false
	s3.heads[0].crash_tick = 0
	s3.heads[0].gone = true
	_run_until(s3, {}, 120, func() -> bool: return false)
	_check(not s3.heads[0].spirit, "a player who left leaves no spirit")

# --- Arenas ----------------------------------------------------------------------------------

func _arenas() -> void:
	var unfair := 0
	var worst := 0.0
	var gen_max := 0.0
	var hash_bad := 0
	var shapes := {}
	var layouts := {}
	for n in range(2, 9):
		for k in range(14):
			var g0 := Time.get_ticks_usec()
			var a := SwerveArena.generate(9000 + n * 100 + k, n)
			gen_max = maxf(gen_max, (Time.get_ticks_usec() - g0) / 1000.0)
			shapes[a.shape] = true
			layouts[a.layout] = true
			if a.spawns.size() != n or not a.fair(n):
				unfair += 1
			worst = maxf(worst, float(a.spread()[0]))
			if SwerveArena.from_desc(a.describe()).geometry_hash() != a.geometry_hash():
				hash_bad += 1
			# Every spawn is inside, clear of obstacles, with room ahead.
			for i in range(n):
				var m := a.spot_measures(i)
				if float(m[0]) < 140.0:
					unfair += 1
	_check(unfair == 0, "%d generated arenas (2-8 heads) are fair from every start spot (worst ahead-spread %.2f)" % [7 * 14, worst])
	_check(hash_bad == 0, "an arena rebuilt from its description has the same geometry hash")
	_check(shapes.size() >= 4 and layouts.size() >= 5, "arenas vary: %d shapes, %d obstacle layouts seen" % [shapes.size(), layouts.size()])
	print("[swerve-test] arena generation: max %.0f ms" % gen_max)

# --- Collisions --------------------------------------------------------------------------------

func _walls() -> void:
	var sim := _sim(2)
	_place(sim.heads[0], Vector2(400, 250), 0.0)
	_place(sim.heads[1], Vector2(100, 450), PI)
	var ticks := _run_until(sim, {}, 600, func() -> bool: return not sim.heads[0].alive and not sim.heads[1].alive)
	_check(ticks > 0 and sim.heads[0].crash_by == -2 and sim.heads[1].crash_by == -2, "heads driving into the wall are out, by the wall")
	_check(absf(sim.heads[0].pos.x - 800.0) < 8.0, "a head is stopped at the wall (x %.1f)" % sim.heads[0].pos.x)
	# Obstacles.
	var a := _box(1)
	a.obstacles = [[0, Vector2(500, 250), 40.0, 40.0, 0.0]]
	var s2 := SwerveSim.new()
	s2.start(a, [0], 1)
	s2.orbs_on = false
	s2.spirits_on = false
	_place(s2.heads[0], Vector2(300, 250), 0.0)
	s2.heads[0].gap_at = 1e9
	_run_until(s2, {}, 300, func() -> bool: return not s2.heads[0].alive)
	_check(not s2.heads[0].alive and s2.heads[0].crash_by == -3 and absf(s2.heads[0].pos.x - 460.0) < 8.0, "a head hits an obstacle (by %d at x %.0f)" % [s2.heads[0].crash_by, s2.heads[0].pos.x])

func _trails() -> void:
	# A rival's trail: 0 lays a line along y=250, then 1 crosses it.
	var sim := _sim(2)
	_place(sim.heads[0], Vector2(100, 250), 0.0)
	_place(sim.heads[1], Vector2(400, 480), -PI * 0.5)
	sim.heads[1].alive = false
	_run_until(sim, {}, 300, func() -> bool: return sim.heads[0].pos.x > 700.0)
	sim.heads[0].alive = false
	sim.heads[1].alive = true
	_run_until(sim, {}, 300, func() -> bool: return not sim.heads[1].alive)
	_check(not sim.heads[1].alive and sim.heads[1].crash_by == 0 and sim.heads[1].pos.y > 250.0 and sim.heads[1].pos.y < 262.0,
		"crossing a rival's trail is a crash, by that rival (y %.1f)" % sim.heads[1].pos.y)
	# Your own trail: a tight circle comes back round onto itself.
	var s2 := _sim(1)
	_place(s2.heads[0], Vector2(400, 250), 0.0)
	var t := _run_until(s2, {0: 1.0}, 600, func() -> bool: return not s2.heads[0].alive)
	_check(t > 0 and s2.heads[0].crash_by == 0, "a head circling onto its own trail is out by its own trail after %.2f s" % (t * SwerveSim.DT))
	# Its own neck never counts: straight and gentle turns live on.
	var s3 := _sim(1)
	_place(s3.heads[0], Vector2(100, 250), 0.0)
	_run_until(s3, {0: 0.3}, 120, func() -> bool: return not s3.heads[0].alive)
	_check(s3.heads[0].alive, "a head never hits the trail just behind it")
	# Head-on: two heads meeting on one line go out on the same tick and share a place.
	var s4 := _sim(2)
	_place(s4.heads[0], Vector2(200, 250), 0.0)
	_place(s4.heads[1], Vector2(600, 250), PI)
	_run_until(s4, {}, 300, func() -> bool: return not s4.heads[0].alive or not s4.heads[1].alive)
	_check(not s4.heads[0].alive and not s4.heads[1].alive and s4.heads[0].crash_tick == s4.heads[1].crash_tick and s4.heads[0].place == s4.heads[1].place,
		"a head-on meeting is a draw: both out on tick %d, place %d" % [s4.heads[0].crash_tick, s4.heads[0].place])
	_check(s4.heads[0].points == 0 and s4.heads[1].points == 0, "nobody scores off a draw")

func _hitbox() -> void:
	# Wall crash distance matches SwerveSim.hit_radius(w) for thin, normal and fat heads.
	for case: Array in [
		["thin", SwerveSim.Orb.THIN, SwerveSim.THIN_W],
		["normal", -1, SwerveSim.WIDTH],
		["fat", SwerveSim.Orb.RIVAL_FAT, SwerveSim.FAT_W],
	]:
		var sim := _sim(1)
		_place(sim.heads[0], Vector2(740, 250), 0.0)
		if int(case[1]) >= 0:
			sim.heads[0].fx[int(case[1])] = 10.0
		_run_until(sim, {}, 120, func() -> bool: return not sim.heads[0].alive)
		var dist_to_wall := 800.0 - sim.heads[0].pos.x
		var want := SwerveSim.hit_radius(float(case[2]))
		_check(not sim.heads[0].alive and absf(dist_to_wall - want) <= SwerveSim.CELL + 1.6,
			"%s head stops at wall near hit_radius (%.2f vs %.2f)" % [case[0], dist_to_wall, want])
	# Trail crash distance matches hit_radius(head) + trail_width * 0.5 (no invisible bloat).
	var st := _sim(2)
	_place(st.heads[0], Vector2(100, 250), 0.0)
	_place(st.heads[1], Vector2(400, 320), -PI * 0.5)
	st.heads[1].alive = false
	_run_until(st, {}, 300, func() -> bool: return st.heads[0].pos.x > 650.0)
	st.heads[0].alive = false
	st.heads[1].alive = true
	_run_until(st, {}, 120, func() -> bool: return not st.heads[1].alive)
	var dist_to_trail := st.heads[1].pos.y - 250.0
	var want_trail := SwerveSim.hit_radius(SwerveSim.WIDTH) + SwerveSim.WIDTH * 0.5
	_check(not st.heads[1].alive and absf(dist_to_trail - want_trail) <= SwerveSim.CELL + 1.6,
		"normal head meets normal trail at hit_radius + half-width (%.2f vs %.2f)" % [dist_to_trail, want_trail])
	# Diagonal 45-degree thin trail has zero grid leaks.
	var sd := _sim(2)
	_place(sd.heads[0], Vector2(200, 150), PI * 0.25)
	sd.heads[0].fx[SwerveSim.Orb.THIN] = 10.0
	sd.heads[1].alive = false
	_run_until(sd, {}, 140, func() -> bool: return sd.heads[0].pos.x > 340.0)
	sd.heads[0].alive = false
	sd.heads[1].alive = true
	_place(sd.heads[1], Vector2(320, 190), 3.0 * PI * 0.25)
	sd.heads[1].fx[SwerveSim.Orb.THIN] = 10.0
	_run_until(sd, {}, 120, func() -> bool: return not sd.heads[1].alive)
	_check(not sd.heads[1].alive and sd.heads[1].crash_by == 0, "45-degree thin trail is solid with no diagonal leaks")
	# Fat head hitting the tip of a thin trail straight-on never slips between probe angles.
	var sf := _sim(2)
	_place(sf.heads[0], Vector2(200, 250), 0.0)
	sf.heads[0].fx[SwerveSim.Orb.THIN] = 10.0
	sf.heads[1].alive = false
	_run_until(sf, {}, 60, func() -> bool: return sf.heads[0].pos.x > 260.0)
	var tip_x := sf.heads[0].pos.x
	sf.heads[0].alive = false
	sf.heads[1].alive = true
	_place(sf.heads[1], Vector2(tip_x + 40.0, 252.0), PI)
	sf.heads[1].fx[SwerveSim.Orb.RIVAL_FAT] = 10.0
	_run_until(sf, {}, 60, func() -> bool: return not sf.heads[1].alive)
	_check(not sf.heads[1].alive and sf.heads[1].crash_by == 0 and sf.heads[1].pos.x > tip_x,
		"fat head hits thin trail tip cleanly (stopped at x %.1f vs tip %.1f)" % [sf.heads[1].pos.x, tip_x])

func _gaps() -> void:
	# 0 runs along y=250 and leaves one gap; 1 aims through it, 2 aims beside it.
	var sim := _sim(3)
	var h := sim.heads[0]
	_place(h, Vector2(100, 250), 0.0)
	h.gap_at = 300.0
	sim.heads[1].alive = false
	sim.heads[2].alive = false
	var opened := -1.0
	var closed := -1.0
	for i in range(400):
		sim.step({})
		if opened < 0.0 and h.in_gap():
			opened = h.pos.x
		if opened >= 0.0 and closed < 0.0 and not h.in_gap():
			closed = h.pos.x
		if h.pos.x > 760.0:
			break
	h.alive = false
	var gap_len := closed - opened
	_check(opened > 0.0 and closed > opened and gap_len >= SwerveSim.GAP_BASE, "a gap opens in the trail: %.0f long at x %.0f" % [gap_len, opened])
	var mid := (opened + closed) * 0.5
	var empty := 0
	for x in range(int(opened + 4), int(closed - 4)):
		if sim.cell_at(Vector2(x, 250)) == 0:
			empty += 1
	_check(empty >= int(gap_len - 8) - 1, "the gap's cells are empty (%d of %d)" % [empty, int(gap_len - 8)])
	_place(sim.heads[1], Vector2(mid, 420), -PI * 0.5)
	_place(sim.heads[2], Vector2(mid + 80.0, 420), -PI * 0.5)
	sim.heads[1].alive = true
	sim.heads[2].alive = true
	sim.heads[1].gap_at = 1e9
	sim.heads[2].gap_at = 1e9
	_run_until(sim, {}, 160, func() -> bool: return sim.heads[1].pos.y < 150.0)
	_check(sim.heads[1].alive and sim.heads[1].pos.y < 200.0, "a head slips through the gap")
	_check(not sim.heads[2].alive and sim.heads[2].crash_by == 0, "a head beside the gap crashes")
	# Gaps come regularly: bot rounds, gaps per distance driven.
	var dist := 0.0
	var gaps := 0
	for r in range(6):
		var sr := _round(300 + r, [1, 1, 2, 2])
		for hh in sr.heads:
			dist += hh.dist
			gaps += hh.gaps
	var every := dist / maxf(1.0, gaps)
	_check(every > 200.0 and every < 420.0, "a gap opens every %.0f units of trail on average (%d gaps)" % [every, gaps])

# --- Power-ups -----------------------------------------------------------------------------------

func _take(kind: int) -> SwerveSim:
	var sim := _sim(3)
	_place(sim.heads[0], Vector2(200, 100), 0.0)
	_place(sim.heads[1], Vector2(200, 250), 0.0)
	_place(sim.heads[2], Vector2(200, 400), 0.0)
	sim.put_orb(kind, Vector2(215, 100))
	sim.step({})
	sim.step({})
	return sim

func _orbs() -> void:
	var sim := _take(SwerveSim.Orb.BOOST)
	_check(sim.orbs.is_empty() and sim.heads[0].fx.has(SwerveSim.Orb.BOOST), "driving through an orb takes it")
	_check(is_equal_approx(sim.speed_of(sim.heads[0]), SwerveSim.SPEED * SwerveSim.BOOST_MUL) and is_equal_approx(sim.speed_of(sim.heads[1]), SwerveSim.SPEED),
		"SPEED UP: only the taker is faster")
	sim = _take(SwerveSim.Orb.SLOW)
	_check(is_equal_approx(sim.speed_of(sim.heads[0]), SwerveSim.SPEED * SwerveSim.SLOW_MUL), "SLOW DOWN: the taker slows")
	sim = _take(SwerveSim.Orb.THIN)
	_check(is_equal_approx(SwerveSim.width_of(sim.heads[0]), SwerveSim.THIN_W) and is_equal_approx(SwerveSim.width_of(sim.heads[1]), SwerveSim.WIDTH),
		"THIN TRAIL: the taker's trail thins")
	sim = _take(SwerveSim.Orb.RIVAL_FAST)
	_check(sim.speed_of(sim.heads[1]) > SwerveSim.SPEED * 1.2 and is_equal_approx(sim.speed_of(sim.heads[0]), SwerveSim.SPEED), "RIVALS FAST: everyone else speeds up")
	sim = _take(SwerveSim.Orb.RIVAL_FAT)
	_check(is_equal_approx(SwerveSim.width_of(sim.heads[2]), SwerveSim.FAT_W) and is_equal_approx(SwerveSim.width_of(sim.heads[0]), SwerveSim.WIDTH),
		"RIVALS FAT: everyone else's trail fattens")
	sim = _take(SwerveSim.Orb.RIVAL_REVERSE)
	var a_tele := sim.heads[1].ang
	sim.step({0: 1.0, 1: 1.0})
	_check(SwerveSim.reverse_telegraphing(sim.heads[1]) and sim.heads[1].ang > a_tele,
		"RIVALS REVERSED: brief telegraph warning before steering inverts")
	for _i in range(int(ceil(SwerveSim.REVERSE_TELEGRAPH / SwerveSim.DT)) + 2):
		sim.step({})
	var a0 := sim.heads[1].ang
	var b0 := sim.heads[0].ang
	sim.step({0: 1.0, 1: 1.0})
	_check(SwerveSim.reverse_active(sim.heads[1]) and sim.heads[1].ang < a0 and sim.heads[0].ang > b0,
		"RIVALS REVERSED: after telegraph, a rival steering right turns left, the taker doesn't")
	# GHOST: through a trail and out the other side.
	sim = _sim(2)
	_place(sim.heads[0], Vector2(100, 250), 0.0)
	sim.heads[1].alive = false
	_run_until(sim, {}, 300, func() -> bool: return sim.heads[0].pos.x > 700.0)
	sim.heads[0].alive = false
	sim.heads[1].alive = true
	_place(sim.heads[1], Vector2(400, 300), -PI * 0.5)
	sim.heads[1].fx[SwerveSim.Orb.GHOST] = 1.0
	var before := _trail_cells(sim)
	_run_until(sim, {}, 50, func() -> bool: return false)
	_check(sim.heads[1].alive and sim.heads[1].pos.y < 230.0, "GHOST: a head passes through a trail")
	_check(_trail_cells(sim) == before, "GHOST: a ghost leaves no trail")
	# A ghost running out on top of a trail lasts until it's clear.
	sim = _sim(2)
	_place(sim.heads[0], Vector2(100, 250), 0.0)
	sim.heads[1].alive = false
	_run_until(sim, {}, 300, func() -> bool: return sim.heads[0].pos.x > 700.0)
	sim.heads[0].alive = false
	sim.heads[1].alive = true
	_place(sim.heads[1], Vector2(300, 250), 0.0)
	sim.heads[1].fx[SwerveSim.Orb.GHOST] = 0.02
	_run_until(sim, {}, 40, func() -> bool: return not sim.heads[1].alive)
	_check(sim.heads[1].alive and sim.heads[1].fx.has(SwerveSim.Orb.GHOST), "GHOST: never ends inside a trail")
	# WRAP: out one wall, in the other.
	sim = _sim(1)
	_place(sim.heads[0], Vector2(700, 250), 0.0)
	sim.heads[0].fx[SwerveSim.Orb.WRAP] = 3.0
	var jumped := false
	for i in range(80):
		sim.step({})
		for e: Array in sim.events:
			if int(e[0]) == SwerveSim.Ev.WRAP_JUMP:
				jumped = true
	_check(sim.heads[0].alive and jumped and sim.heads[0].pos.x < 200.0, "WRAP WALLS: a head leaving at the right comes back at the left (x %.0f)" % sim.heads[0].pos.x)
	# WIPE: every trail goes.
	sim = _take(SwerveSim.Orb.BOOST)
	_run_until(sim, {}, 60, func() -> bool: return false)
	var cells := _trail_cells(sim)
	sim.put_orb(SwerveSim.Orb.WIPE, sim.heads[1].pos + Vector2(14, 0))
	sim.step({})
	_check(cells > 500 and _trail_cells(sim) < 40 and sim.strokes.size() <= 3, "WIPE: %d trail cells down to %d" % [cells, _trail_cells(sim)])
	# The mix: helping, hurting, wiping all come up, and a WIPE never in the first 8 s.
	var kinds := {}
	var early_wipe := false
	# Rounds until every kind has shown (a WIPE is the rarest), at most 48.
	for r in range(48):
		if kinds.size() == SwerveSim.Orb.size() and r >= 16:
			break
		var s := SwerveSim.new()
		s.start(SwerveArena.generate(400 + r, 4), [0, 1, 2, 3], r)
		var bots := [SwerveBot.new(2, 1), SwerveBot.new(2, 2), SwerveBot.new(2, 3), SwerveBot.new(2, 4)]
		while not s.over() and s.tick < 60 * 40:
			var turns := {}
			for h in s.heads:
				if h.alive:
					turns[h.slot] = bots[h.slot].think(s, h, SwerveSim.DT)
			s.step(turns)
			for e: Array in s.events:
				if int(e[0]) == SwerveSim.Ev.ORB_SPAWN:
					kinds[int(e[1])] = true
					if int(e[1]) == SwerveSim.Orb.WIPE and s.time() < 8.0:
						early_wipe = true
	_check(kinds.size() == SwerveSim.Orb.size(), "all %d orb kinds turn up in bot rounds (%d seen)" % [SwerveSim.Orb.size(), kinds.size()])
	_check(not early_wipe, "no WIPE orb in a round's first 8 s")

# --- Scoring -------------------------------------------------------------------------------------

func _scoring() -> void:
	# Four heads straight at the wall from different distances: out in order.
	var sim := _sim(4)
	for i in range(4):
		_place(sim.heads[i], Vector2(700 - i * 120, 80 + i * 110), 0.0)
	_run_until(sim, {}, 900, func() -> bool: return sim.over())
	var pts := sim.heads.map(func(h: SwerveSim.Head) -> int: return h.points)
	var places := sim.heads.map(func(h: SwerveSim.Head) -> int: return h.place)
	_check(pts == [0, 1, 2, 3], "a point for every rival out before you: %s" % str(pts))
	_check(places == [4, 3, 2, 1], "places run 4-3-2-1: %s" % str(places))
	_check(sim.over() and sim.alive_count() == 1, "the round is over with one head left")
	# The match: the target with a two-point lead. The server is loaded
	# here, not named: it needs the autoloads, which a -s script's own
	# compile comes before.
	var Server: GDScript = load("res://scripts/swerve/swerve_server.gd")
	var host := Node.new()
	var srv = Server.new(host)
	srv.target = 20
	var a = Server.Rec.new()
	a.id = 1
	var b = Server.Rec.new()
	b.id = 2
	srv.players = {1: a, 2: b}
	a.score = 20
	b.score = 19
	_check(srv._champion() == null, "20-19 at a target of 20: no champion yet (2-point lead)")
	a.score = 21
	_check(srv._champion() == a, "21-19: champion")
	a.score = 19
	b.score = 18
	_check(srv._champion() == null, "19-18: under the target")
	a.score = 24
	b.score = 23
	_check(srv._champion() == a, "24-23: four past the target, any lead wins")
	a.score = 23
	b.score = 22
	_check(srv._champion() == null, "23-22: not yet")
	a.score = 24
	b.score = 24
	_check(srv._champion() == null, "24-24: a tie never wins")
	host.free()

# --- Mirror --------------------------------------------------------------------------------------

## A client's mirror, built only from SW_TRAIL pieces sent every 2 ticks,
## matches the host's grid.
func _mirror() -> void:
	var a := SwerveArena.generate(777, 4)
	var host := SwerveSim.new()
	host.start(a, [0, 1, 2, 3], 31)
	var mirror := SwerveSim.new()
	mirror.mirror_start(SwerveArena.from_desc(a.describe()), 4)
	var bots := [SwerveBot.new(1, 1), SwerveBot.new(1, 2), SwerveBot.new(2, 3), SwerveBot.new(0, 4)]
	var closed := {}
	var wiped := false
	while not host.over() and host.tick < 60 * 60:
		var turns := {}
		for h in host.heads:
			if h.alive:
				turns[h.slot] = bots[h.slot].think(host, h, SwerveSim.DT)
		host.step(turns)
		for e: Array in host.events:
			if int(e[0]) == SwerveSim.Ev.WIPE:
				mirror.wipe()
				closed.clear()
				wiped = true
		if host.tick % 2 == 0 or host.over():
			for s in host.strokes:
				var n := s.pts.size()
				if n > s.sent or (s.closed and not closed.has(s)):
					mirror.apply_piece([s.slot, s.no, s.sent, s.pts.slice(s.sent), s.ticks.slice(s.sent), s.width, s.closed, s.spirit])
					s.sent = n
					if s.closed:
						closed[s] = true
	var host_cells := 0
	var both := 0
	var extra := 0
	for i in range(host.occ.size()):
		var hv := host.occ[i]
		var mv := mirror.occ[i]
		var ht := hv > 0 and hv < SwerveSim.OUT
		var mt := mv > 0 and mv < SwerveSim.OUT
		if ht:
			host_cells += 1
			if mt:
				both += 1
		elif mt:
			extra += 1
	var cover := float(both) / maxf(1.0, host_cells)
	var over := float(extra) / maxf(1.0, host_cells)
	_check(host_cells > 2000 and cover > 0.95 and over < 0.08,
		"a mirror built from trail pieces matches the host: %.1f%% of %d cells, %.1f%% extra%s" % [cover * 100.0, host_cells, over * 100.0, " (after a wipe)" if wiped else ""])

# --- Determinism and bots ------------------------------------------------------------------------

func _round(seed: int, skills: Array) -> SwerveSim:
	var s := SwerveSim.new()
	s.start(SwerveArena.generate(seed, skills.size()), range(skills.size()), seed)
	var bots: Array = []
	for i in range(skills.size()):
		bots.append(SwerveBot.new(int(skills[i]), seed * 10 + i))
	while not s.over() and s.tick < 60 * 90:
		var turns := {}
		for h in s.heads:
			if h.alive:
				turns[h.slot] = bots[h.slot].think(s, h, SwerveSim.DT)
		s.step(turns)
	return s

func _determinism() -> void:
	var a := _round(4242, [0, 1, 2, 1])
	var b := _round(4242, [0, 1, 2, 1])
	_check(a.tick == b.tick and str(a.crash_log) == str(b.crash_log), "the same seed and bots replay the same round (%d ticks)" % a.tick)

func _bots() -> void:
	var wins := [0, 0, 0]
	var life := [0.0, 0.0, 0.0]
	var rounds := 24
	for r in range(rounds):
		# Seats rotate so no skill always gets the same spot.
		var skills: Array = [[0, 1, 2], [1, 2, 0], [2, 0, 1]][r % 3]
		var s := _round(6000 + r, skills)
		for h in s.heads:
			var k: int = skills[h.slot]
			life[k] += (h.crash_tick if h.crash_tick > 0 else s.tick) * SwerveSim.DT
			if h.place == 1 and s.alive_count() <= 1:
				wins[k] += 1
	for k in range(3):
		life[k] /= rounds
	print("[swerve-test] bots over %d 3-way rounds: wins easy %d / normal %d / hard %d, life %.1f / %.1f / %.1f s" % [rounds, wins[0], wins[1], wins[2], life[0], life[1], life[2]])
	_check(wins[2] > wins[1] and wins[1] > wins[0], "bots get better easy -> normal -> hard (wins %s)" % str(wins))
	_check(life[2] > life[0] * 1.4, "a hard bot lasts much longer than an easy one (%.1f vs %.1f s)" % [life[2], life[0]])
