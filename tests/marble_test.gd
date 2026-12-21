extends SceneTree
## Dropline's headless checks (no network, no rendering): course building,
## the marble physics (rest, slopes, inertia, the push cap, falls and
## respawns, knocks conserving momentum, sweepers, ice), determinism,
## client prediction and reconciliation, and bots racing every course to the
## finish. Exit code 1 on any failure.
##   $GODOT --headless --path . -s res://tests/marble_test.gd
##   ... -- --verbose     per-course bot race details

const P := preload("res://scripts/marble/marble_physics.gd")
const DT := 1.0 / 60.0

var _fails := 0
var _verbose := false

func _init() -> void:
	_verbose = "--verbose" in OS.get_cmdline_user_args()
	_courses()
	_generated()
	_ladder()
	_rest_and_slopes()
	_inertia_and_cap()
	_fall_and_respawn()
	_knocks()
	_sweeper_and_ice()
	_pusher_and_tilt()
	_hop_and_boost()
	_bot_pace()
	_determinism()
	_prediction()
	_bot_races()
	print("[marble-test] %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	preload("res://tests/test_quit.gd").now(self, 1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	if ok:
		if _verbose:
			print("  ok   ", what)
	else:
		_fails += 1
		print("  FAIL ", what)

# --- Courses ----------------------------------------------------------------------

func _courses() -> void:
	print("[marble-test] courses")
	for id: String in CourseDefs.ids():
		var c := CourseDefs.build(id)
		print("  ", c.describe())
		_check(c.problems.is_empty(), "%s builds without problems" % id)
		_check(c.path.size() == c.widths.size() and c.path.size() == c.marks.size() and c.path.size() == c.dist.size(), "%s path arrays line up" % id)
		# Every grid slot and every respawn point stands on the course.
		for slot in range(8):
			_check(_settles(c, c.grid(slot)), "%s grid slot %d is on the course" % [id, slot])
		for cp in range(c.gate_count() + 1):
			for slot in [0, 3, 7]:
				_check(_settles(c, c.respawn(cp, slot)), "%s respawn cp %d slot %d is on the course" % [id, cp, slot])

## The course generator: 200 seeds build, fit the length band, put a
## checkpoint before every hazard, keep planks inside the measured caps,
## are quick to make and the same every time (geometry hash); a few are
## checked in depth (grid, respawns, bots). GOLDEN pins one seed's
## geometry: if it changes, bump CourseGen.VERSION (old clients would
## otherwise build a different course from the same id) and update it.
const GOLDEN_SEED := 4242
const GOLDEN_HASH := "62f18873590a"
const HAZARD_PIECE := {"plank": "bridge", "hops": "bridge", "sweeper": "sweeper", "posts": "posts", "ice": "ice", "jump": "gap", "narrows": "funnel", "steps": "drop", "cut": "corner_cut", "leap": "corner_cut", "pusher": "pusher", "tilt": "tilt_deck"}

func _generated() -> void:
	print("[marble-test] generated courses")
	_check(CourseGen.parse(CourseGen.id_for(123)) == [CourseGen.VERSION, 123], "generated ids round-trip")
	_check(not CourseGen.is_generated("meadow") and CourseDefs.has(CourseGen.id_for(7)), "classic and generated ids tell apart")
	_check(not CourseDefs.has("g%d.5" % (CourseGen.VERSION + 1)), "a newer generator's id is not built as ours")
	var worst_ms := 0.0
	var times: Array = []
	var themes := {}
	var feats := {}
	var bad := 0
	for sd in range(200):
		# The quickest of three (a busy machine can stall any one call).
		var best_ms := INF
		var d := {}
		var c: MarbleCourse
		# The fastest of a few tries: a course costs the same every time, so
		# a slow try is the machine busy elsewhere (more tries if it looks slow).
		var tries := 0
		while tries < 3 or (best_ms > 20.0 and tries < 12):
			var t0 := Time.get_ticks_usec()
			d = CourseGen.def(sd)
			c = CourseDefs.make(d, CourseGen.id_for(sd))
			best_ms = minf(best_ms, (Time.get_ticks_usec() - t0) / 1000.0)
			tries += 1
		worst_ms = maxf(worst_ms, best_ms)
		times.append(best_ms)
		var ok := c.problems.is_empty() and c.length() >= CourseGen.LENGTH[0] and c.length() <= CourseGen.LENGTH[1]
		# Same seed, same course.
		ok = ok and CourseDefs.make(CourseGen.def(sd)).geometry_hash() == c.geometry_hash()
		themes[d.theme] = int(themes.get(d.theme, 0)) + 1
		var pieces: Array = d.pieces
		var tags: Array = d.tags
		for h: String in d.features:
			feats[h] = int(feats.get(h, 0)) + 1
		# Every hazard block has a checkpoint before its hazard piece.
		var i := 0
		while i < pieces.size():
			var tag := str(tags[i])
			if HAZARD_PIECE.has(tag):
				var cp_at := -1
				var hz_at := -1
				var j := i
				while j < pieces.size() and str(tags[j]) == tag:
					if str(pieces[j][0]) == "checkpoint" and cp_at < 0:
						cp_at = j
					if str(pieces[j][0]) == HAZARD_PIECE[tag] and hz_at < 0 and cp_at >= 0:
						hz_at = j
					j += 1
				ok = ok and cp_at >= 0 and hz_at > cp_at
				i = j
			else:
				i += 1
		for p: Array in pieces:
			if str(p[0]) == "bridge":
				ok = ok and float(p[2]) >= CourseGen.PLANK_W[0] - 0.001 and float(p[1]) <= CourseGen.plank_max(float(p[2])) + 0.001
		if not ok:
			bad += 1
			print("  bad seed %d: %s" % [sd, c.describe()])
	_check(bad == 0, "200 generated courses build, fit %.0f-%.0f m, checkpoint every hazard, planks in caps (%d bad)" % [CourseGen.LENGTH[0], CourseGen.LENGTH[1], bad])
	# Well inside the ~200 ms a hitch would take (it runs at the countdown);
	# about 1 ms on an idle core, so the median says more than the worst.
	times.sort()
	_check(worst_ms < 200.0 and float(times[times.size() / 2]) < 10.0, "a course generates without a hitch (median %.1f ms, worst %.1f ms)" % [times[times.size() / 2], worst_ms])
	_check(themes.size() == CourseGen.THEME_IDS.size(), "every theme comes up (%s)" % str(themes))
	_check(feats.size() >= 8, "every hazard kind comes up (%s)" % str(feats))
	var golden := CourseDefs.make(CourseGen.def(GOLDEN_SEED)).geometry_hash()
	if GOLDEN_HASH == "":
		print("  golden seed %d hash %s (set GOLDEN_HASH)" % [GOLDEN_SEED, golden])
	else:
		_check(golden == GOLDEN_HASH, "seed %d still builds the same course (hash %s, pinned %s): bump CourseGen.VERSION if it changed on purpose" % [GOLDEN_SEED, golden, GOLDEN_HASH])
	print("  200 seeds: median %.1f ms, worst %.1f ms, themes %s, hazards %s" % [times[times.size() / 2], worst_ms, str(themes), str(feats)])
	# A few in depth: the grid and every respawn stand, bots get round.
	for sd in [0, 1, 2, 3, 4, 5]:
		var id := CourseGen.id_for(sd)
		var c := CourseDefs.build(id)
		var stand := true
		for slot in range(8):
			stand = stand and _settles(c, c.grid(slot))
		for cp in range(c.gate_count() + 1):
			for slot in [0, 3, 7]:
				stand = stand and _settles(c, c.respawn(cp, slot))
		_check(stand, "%s: grid and respawns stand on the course" % id)
		var field := _race(c, 1, 8, 5)
		_check(field.finished == 8 and field.last < c.par * 2.5, "%s (%s): 8 normal bots finish inside the time limit (%d finish, first %.1f, last %.1f of %.0f s, %d falls, progress %s)" % [id, c.name, field.finished, field.time, field.last, c.par * 2.5, field.falls, str(field.progress)])

## A marble dropped here comes to rest on the course (does not fall).
## Quick races follow SkillLadder: easy first, a win steps up, a pick stays.
## (MarbleConfig needs the Settings autoload, so this checks the rule it uses.)
func _ladder() -> void:
	SkillLadder.reset_for_tests()
	const ID := "marble"
	_check(MarbleBot.pick_level(-1, ID) == 0, "a newcomer's quick race is against easy bots")
	SkillLadder.report(ID, true)
	_check(MarbleBot.pick_level(-1, ID) == 1, "a quick match won steps the bots up")
	SkillLadder.report(ID, false)
	SkillLadder.report(ID, false)
	_check(MarbleBot.pick_level(-1, ID) == 0, "two lost step them back down")
	SkillLadder.report(ID, true)
	_check(MarbleBot.pick_level(2, ID) == 2 and MarbleBot.pick_level(0, ID) == 0, "a picked skill stays put")
	SkillLadder.reset_for_tests()

func _settles(c: MarbleCourse, at: Vector3) -> bool:
	var st := P.MarbleState.new()
	P.place(st, c, at, 0)
	st.idx = c.nearest(at, 0, 0, c.path.size())
	for _i in range(40):
		P.step(st, Vector2.ZERO, DT, c, 0.0)
	return not st.falling() and st.grounded

## A tiny course for physics checks: a flat pad, a ramp, a flat, the finish.
func _lab(pieces: Array) -> MarbleCourse:
	var c := MarbleCourse.new()
	c.id = "lab"
	c.begin(Vector3(0, 10, 0), Vector3(0, 0, -1), 6.0, 6.0)
	for p: Array in pieces:
		c.callv(str(p[0]), p.slice(1))
	c.done()
	return c

# --- Physics ----------------------------------------------------------------------

func _rest_and_slopes() -> void:
	print("[marble-test] rest and slopes")
	var c := _lab([["flat", 20.0], ["checkpoint"], ["ramp", 20.0, 5.0], ["flat", 20.0], ["checkpoint"], ["flat", 60.0]])
	var st := P.MarbleState.new()
	P.place(st, c, c.grid(0), 0)
	for _i in range(120):
		P.step(st, Vector2.ZERO, DT, c, 0.0)
	_check(st.grounded and absf(st.pos.y - (10.0 + P.RADIUS)) < 0.05, "a marble rests on flat ground (y %.3f)" % st.pos.y)
	_check(st.vel.length() < 0.05, "and stays still (%.3f m/s)" % st.vel.length())
	# On the ramp it rolls downhill without any push.
	var on_ramp := c.path[c.checkpoints[0].path_i + 8] + Vector3(0, 0.55, 0)
	P.place(st, c, on_ramp, 0)
	st.idx = c.checkpoints[0].path_i + 8
	for _i in range(60):
		P.step(st, Vector2.ZERO, DT, c, 0.0)
	_check(st.vel.z < -2.0 and st.grounded, "a ramp pulls the marble downhill (vz %.2f)" % st.vel.z)

func _inertia_and_cap() -> void:
	print("[marble-test] inertia and push cap")
	var c := _lab([["flat", 120.0], ["checkpoint"], ["flat", 10.0], ["checkpoint"], ["flat", 10.0]])
	var st := P.MarbleState.new()
	P.place(st, c, c.grid(1), 0)
	for _i in range(10):
		P.step(st, Vector2.ZERO, DT, c, 0.0)
	var push := Vector2(0, -1)
	for _i in range(6):
		P.step(st, push, DT, c, 0.0)
	var v01 := st.vel.length()
	_check(v01 > 0.5 and v01 < 2.5, "a push accelerates, it does not set speed (%.2f m/s after 0.1 s)" % v01)
	for _i in range(240):
		P.step(st, push, DT, c, 0.0)
	var top := Vector2(st.vel.x, st.vel.z).length()
	_check(top > P.PUSH_CAP - 1.5 and top < P.PUSH_CAP + 0.6, "pushing on flat tops out near the cap (%.2f m/s)" % top)
	# Let go: it keeps rolling for a good while (momentum).
	for _i in range(60):
		P.step(st, Vector2.ZERO, DT, c, 0.0)
	var coast := Vector2(st.vel.x, st.vel.z).length()
	_check(coast > top * 0.55, "letting go keeps most of the speed for a second (%.2f m/s)" % coast)
	# Pushing back brakes harder than pushing on accelerates.
	var dir := Vector2(st.vel.x, st.vel.z).normalized()
	var before := Vector2(st.vel.x, st.vel.z).dot(dir)
	for _i in range(12):
		P.step(st, -push, DT, c, 0.0)
	var after := Vector2(st.vel.x, st.vel.z).dot(dir)
	_check(before - after > P.PUSH * 0.2 * 1.2, "leaning back brakes hard (%.2f -> %.2f m/s in 0.2 s)" % [before, after])

func _fall_and_respawn() -> void:
	print("[marble-test] falls and respawns")
	var c := _lab([["flat", 10.0], ["checkpoint"], ["flat", 8.0], ["checkpoint"], ["bridge", 10.0, 1.6], ["flat", 10.0]])
	var st := P.MarbleState.new()
	P.place(st, c, c.grid(0), 2)
	# Roll forward past the first checkpoint, then steer off the side.
	var saw_cp := false
	var saw_fall := false
	var saw_respawn := false
	var fell_at := -1.0
	var t := 0.0
	for _i in range(60 * 8):
		var push := Vector2(0, -1) if st.cp < 1 else Vector2(1, 0)
		if st.falling() or saw_fall:
			push = Vector2.ZERO
		P.step(st, push, DT, c, t)
		t += DT
		if st.events & P.EV_CHECKPOINT:
			saw_cp = true
		if st.events & P.EV_FALL:
			saw_fall = true
			fell_at = t
		if st.events & P.EV_RESPAWN:
			saw_respawn = true
			_check(absf(t - fell_at - P.RESPAWN_DELAY) < 0.05, "respawn comes %.1f s after the fall (%.2f)" % [P.RESPAWN_DELAY, t - fell_at])
			break
	_check(saw_cp and st.cp >= 1, "passing a gate counts a checkpoint (cp %d)" % st.cp)
	_check(saw_fall, "rolling off the edge is a fall")
	_check(saw_respawn, "and the marble respawns")
	var gate: MarbleCourse.Gate = c.checkpoints[st.cp - 1]
	_check(st.pos.distance_to(gate.pos) < 4.0 and st.vel.length() < 0.01, "at the last checkpoint, still (%.1f m off)" % st.pos.distance_to(gate.pos))
	_check(st.ghost > 0.0, "ghosted for a moment after the respawn")
	for _i in range(30):
		P.step(st, Vector2.ZERO, DT, c, t)
	_check(st.grounded and not st.falling(), "and it lands on the course")

func _knocks() -> void:
	print("[marble-test] knocks")
	var a := P.MarbleState.new()
	var b := P.MarbleState.new()
	a.pos = Vector3(0, 0.5, 0)
	b.pos = Vector3(0.95, 0.5, 0)
	a.vel = Vector3(8, 0, 0)
	b.vel = Vector3.ZERO
	var m0 := P.momentum([a, b])
	var s := P.knock(a, b)
	var m1 := P.momentum([a, b])
	_check(s > 7.9, "a head-on knock reports its closing speed (%.2f)" % s)
	_check(m0.distance_to(m1) < 1e-4, "momentum is conserved (%s -> %s)" % [m0, m1])
	_check(b.vel.x > 7.0 and a.vel.x < 1.0, "the moving marble hands its speed on (a %.2f, b %.2f)" % [a.vel.x, b.vel.x])
	_check(a.pos.distance_to(b.pos) >= 2.0 * P.RADIUS - 1e-4, "and they no longer overlap")
	# A glancing blow sends the other off sideways.
	a.pos = Vector3(0, 0.5, 0)
	b.pos = Vector3(0.7, 0.5, 0.65)
	a.vel = Vector3(8, 0, 0)
	b.vel = Vector3.ZERO
	P.knock(a, b)
	_check(b.vel.z > 2.0 and a.vel.z < -1.0, "a glancing knock pushes both apart sideways (a.z %.2f, b.z %.2f)" % [a.vel.z, b.vel.z])
	# A slow nudge still separates them (KNOCK_MIN).
	a.pos = Vector3(0, 0.5, 0)
	b.pos = Vector3(0.98, 0.5, 0)
	a.vel = Vector3(0.3, 0, 0)
	b.vel = Vector3.ZERO
	P.knock(a, b)
	_check(b.vel.x - a.vel.x > P.KNOCK_MIN * 0.9, "a nudge separates at %.1f m/s or more (%.2f)" % [P.KNOCK_MIN, b.vel.x - a.vel.x])
	# Ghosted or falling marbles pass through.
	a.vel = Vector3(5, 0, 0)
	b.pos = Vector3(0.9, 0.5, 0)
	b.ghost = 1.0
	_check(P.knock(a, b) == 0.0, "a ghosted marble is not knocked")
	b.ghost = 0.0
	b.fall = 0.2
	_check(P.knock(a, b) == 0.0, "a falling marble is not knocked")
	# The static form (client prediction) moves only the first marble.
	b.fall = -1.0
	a.pos = Vector3(0, 0.5, 0)
	b.pos = Vector3(0.9, 0.5, 0)
	a.vel = Vector3(6, 0, 0)
	b.vel = Vector3.ZERO
	P.knock(a, b, true)
	_check(b.vel == Vector3.ZERO and b.pos == Vector3(0.9, 0.5, 0) and a.vel.x < 3.5, "a static knock only moves the predicting marble")

func _sweeper_and_ice() -> void:
	print("[marble-test] sweeper and ice")
	var c := _lab([["flat", 4.0], ["sweeper", 10.0, 8.0, 2.0], ["checkpoint"], ["flat", 6.0], ["checkpoint"], ["ice", 30.0], ["flat", 10.0]])
	var sw: MarbleCourse.Sweeper = c.sweepers[0]
	# A marble parked in the bar's path gets shoved.
	var st := P.MarbleState.new()
	var spot := sw.pivot + Vector3(2.5, 0.12, 0)
	P.place(st, c, spot, 0)
	st.idx = c.nearest(spot, 0, 0, c.path.size())
	var swept := false
	var t := 0.0
	for _i in range(60 * 4):
		P.step(st, Vector2.ZERO, DT, c, t)
		t += DT
		if st.events & P.EV_SWEPT:
			swept = true
	_check(swept, "the sweeper's bar reaches a parked marble")
	_check(st.pos.distance_to(spot) > 1.0 or st.falling(), "and shoves it along (%.1f m)" % st.pos.distance_to(spot))
	# Ice: the same push changes a rolling marble's heading much less.
	var turned := []
	for surface in [MarbleCourse.SOLID, MarbleCourse.SLICK]:
		var cc := _lab([["flat", 10.0], ["checkpoint"], ["flat", 4.0], ["checkpoint"], ["flat", 40.0, 8.0, surface]])
		var m := P.MarbleState.new()
		var at := cc.checkpoints[1].pos + Vector3(0, 0.52, -2.0)
		P.place(m, cc, at, 0)
		m.idx = cc.checkpoints[1].path_i + 2
		m.cp = 2
		m.vel = Vector3(0, 0, -8)
		for _i in range(10):
			P.step(m, Vector2.ZERO, DT, cc, 0.0)
		for _i in range(30):
			P.step(m, Vector2(1, 0), DT, cc, 0.0)
		turned.append(m.vel.x)
	_check(turned[1] < turned[0] * 0.5, "ice cuts sideways control (vx %.2f on stone, %.2f on ice)" % [turned[0], turned[1]])

# --- Determinism and prediction ---------------------------------------------------

func _inputs(n: int, seed: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var out: Array = []
	var cur := Vector2(0, -1)
	for i in range(n):
		if i % 20 == 0:
			cur = Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 0.3)).limit_length(1.0)
		out.append(cur)
	return out

## Round 4's main-line hazards: a pusher block shoves a parked marble,
## a tilted deck rolls one to its low side, the edge test sees the edge,
## and a plain sweeper still reaches what it did.
## Bots keep a race: an easy bot well behind the leading player speeds up,
## one well ahead eases off; close by, and for hard bots, their own pace.
func _bot_pace() -> void:
	_check(MarbleBot.pace_for(0, 50.0, []) == 1.0, "no players: own pace")
	_check(MarbleBot.pace_for(0, 50.0, [53.0]) == 1.0, "close behind: own pace")
	_check(MarbleBot.pace_for(0, 10.0, [60.0]) > 1.2, "far behind: faster")
	_check(MarbleBot.pace_for(0, 90.0, [40.0, 60.0]) < 0.8, "far ahead of every player: eases off")
	_check(MarbleBot.pace_for(0, 70.0, [40.0, 68.0]) == 1.0, "near the leading player: own pace")
	_check(MarbleBot.pace_for(2, 10.0, [60.0]) == 1.0, "hard bots race flat out")

func _pusher_and_tilt() -> void:
	print("[marble-test] pusher, tilted deck, edges")
	var c := _lab([["flat", 4.0], ["pusher", 10.0, 5.0, 1, 2.0, 0.0], ["checkpoint"], ["flat", 6.0], ["checkpoint"], ["flat", 10.0]])
	var pb: MarbleCourse.Sweeper = c.sweepers[0]
	_check(pb is MarbleCourse.PushBlock, "a pusher is a PushBlock")
	var b0 := pb.box_at(0.0).center
	var b1 := pb.box_at(PI / 4.0).center
	_check(absf(b0.distance_to(b1) - (pb as MarbleCourse.PushBlock).amp) < 0.01 and absf(b0.y - b1.y) < 0.001, "its block slides sideways by its amplitude")
	var st := P.MarbleState.new()
	var spot := pb.pivot + (pb as MarbleCourse.PushBlock).axis * 1.6 + Vector3(0, 0.12, 0)
	P.place(st, c, spot, 0)
	st.idx = c.nearest(spot, 0, 0, c.path.size())
	var swept := false
	var t := 0.0
	for _i in range(60 * 4):
		P.step(st, Vector2.ZERO, DT, c, t)
		t += DT
		if st.events & P.EV_SWEPT:
			swept = true
	_check(swept and (st.pos.distance_to(spot) > 1.0 or st.falling()), "the block shoves a parked marble (%.1f m)" % st.pos.distance_to(spot))
	var plain := _lab([["flat", 4.0], ["sweeper", 10.0, 8.0, 2.0], ["checkpoint"], ["flat", 6.0], ["checkpoint"], ["flat", 10.0]])
	_check(is_equal_approx(plain.sweepers[0].reach(), plain.sweepers[0].half.x), "a sweeper's reach is its arm")
	# Tilted deck (+14: right side low), heading -Z: the right is +X.
	var d := _lab([["flat", 4.0], ["checkpoint"], ["flat", 4.0], ["checkpoint"], ["tilt_deck", 14.0, 14.0, 5.0], ["flat", 6.0]])
	var mid := 0
	for i in range(d.path.size()):
		if absf(d.dist[i] - (d.dist[d.checkpoints[1].path_i] + 7.0)) < 0.6:
			mid = i
	var m := P.MarbleState.new()
	var at := d.path[mid] + Vector3(0, 0.52, 0)
	P.place(m, d, at, 0)
	m.idx = mid
	m.cp = 2
	for _i in range(40):
		P.step(m, Vector2.ZERO, DT, d, 0.0)
	_check(m.pos.x - at.x > 0.2 and not m.falling(), "a marble on a tilted deck rolls to the low side (%.2f m)" % (m.pos.x - at.x))
	_check(d.floor_under(at) and not d.floor_under(at + Vector3(2.9, 0, 0)), "floor_under: floor mid-deck, none past its edge")
	# A close call: rolling along with the edge 0.2 m beside, then back to the middle.
	var e := _lab([["flat", 4.0], ["checkpoint"], ["flat", 4.0], ["checkpoint"], ["flat", 30.0, 4.0]])
	var cc := MarbleCloseCall.new()
	var r := P.MarbleState.new()
	r.grounded = true
	r.vel = Vector3(0, 0, -5)
	var base := e.checkpoints[1].pos + Vector3(0, 0.5, -3.0)
	var got := false
	for k in range(60):
		r.pos = base + Vector3(1.85 if k < 20 else 0.0, 0, -k * 0.08)
		got = cc.step(r, e, k * DT) or got
	_check(got and cc.count == 1, "a marble saved at the edge is one close call")

func _determinism() -> void:
	print("[marble-test] determinism")
	var c := CourseDefs.build("copper")
	var inputs := _inputs(900, 7)
	var runs: Array = []
	for _r in range(2):
		var st := P.MarbleState.new()
		P.place(st, c, c.grid(2), 2)
		var t := 0.0
		for v: Vector2 in inputs:
			P.step(st, v, DT, c, t)
			t += DT
		runs.append([st.pos, st.vel, st.cp, st.idx])
	_check(runs[0] == runs[1], "the same inputs give the same marble, bit for bit (%s)" % str(runs[0][0]))

## A host and a client 6 ticks apart (100 ms RTT): the client predicts its
## marble, the host acknowledges inputs with snapshots, the client rewinds
## to the host's state and replays what is still unacknowledged. Without
## other marbles the prediction must match the host exactly.
func _prediction() -> void:
	print("[marble-test] prediction and reconciliation")
	var c := CourseDefs.build("meadow")
	var bot := MarbleBot.new(2, 9)
	var ticks := 1500
	var host := P.MarbleState.new()
	var pred := P.MarbleState.new()
	P.place(host, c, c.grid(0), 0)
	P.place(pred, c, c.grid(0), 0)
	var lag := 3  # ticks each way
	var history := {}
	var acked := -1
	var to_host: Array = []   # [arrive_tick, seq, input]
	var to_client: Array = [] # [arrive_tick, ack, state]
	var host_tick := 0
	var worst := 0.0
	var corrections := 0
	for tick in range(ticks):
		# The client's own bot drives (a real client's stick reads its prediction too).
		var inp: Vector2 = bot.think(pred, c, [pred], DT)
		history[tick] = inp
		P.step(pred, inp, DT, c, float(tick) * DT)
		to_host.append([tick + lag, tick, inp])
		# Host: applies the inputs that have arrived, one per tick.
		while not to_host.is_empty() and int(to_host[0][0]) <= tick:
			var m: Array = to_host.pop_front()
			P.step(host, m[2], DT, c, float(int(m[1])) * DT)
			host_tick = int(m[1])
			if host_tick % 2 == 0:
				to_client.append([tick + lag, host_tick, host.copy()])
		# Client: a snapshot arrives -> rewind and replay.
		while not to_client.is_empty() and int(to_client[0][0]) <= tick:
			var s: Array = to_client.pop_front()
			acked = int(s[1])
			var before := pred.pos
			pred = (s[2] as P.MarbleState).copy()
			for k in range(acked + 1, tick + 1):
				P.step(pred, history[k], DT, c, float(k) * DT)
			var err := before.distance_to(pred.pos)
			worst = maxf(worst, err)
			if err > 1e-4:
				corrections += 1
			for k in history.keys():
				if int(k) <= acked:
					history.erase(k)
	_check(worst < 1e-4, "replayed prediction matches the host exactly (worst %.6f m, %d corrections)" % [worst, corrections])
	_check(host.idx > c.path.size() / 2, "and the marble went somewhere (sample %d of %d)" % [host.idx, c.path.size()])

# --- Bots --------------------------------------------------------------------------

func _bot_races() -> void:
	print("[marble-test] bot races")
	for id: String in CourseDefs.ids():
		var c := CourseDefs.build(id)
		for skill in [0, 2]:
			var r := _race(c, skill, 1, 11)
			_check(r.finished == 1, "%s: a lone %s bot finishes (%.1f s, %d falls)" % [id, ["easy", "", "hard"][skill], r.time, r.falls])
			if _verbose:
				print("    ", r)
		var field := _race(c, 1, 8, 5)
		_check(field.finished >= 6, "%s: 8 normal bots, %d finish (first %.1f s, %d falls, %d knocks)" % [id, field.finished, field.time, field.falls, field.knocks])
		print("  %s: solo easy %.1f / hard %.1f s, field of 8: %d finish, first %.1f s, %d falls, %d knocks (par %.0f)" % [
			id, _race(c, 0, 1, 11).time, _race(c, 2, 1, 11).time, field.finished, field.time, field.falls, field.knocks, c.par])

func _race(c: MarbleCourse, skill: int, count: int, seed: int) -> Dictionary:
	var states: Array = []
	var bots: Array = []
	for i in range(count):
		var st := P.MarbleState.new()
		P.place(st, c, c.grid(i), i)
		states.append(st)
		bots.append(MarbleBot.new(skill, seed + i))
	var finished := 0
	var first := 0.0
	var falls := 0
	var knocks := 0
	var last := 0.0
	var t := 0.0
	var limit := c.par * 3.0
	while t < limit and finished < count:
		for i in range(count):
			var st: P.MarbleState = states[i]
			var push: Vector2 = (bots[i] as MarbleBot).think(st, c, states, DT, t)
			P.step(st, push, DT, c, t)
			if st.events & P.EV_FALL:
				falls += 1
			if st.events & P.EV_FINISH:
				finished += 1
				last = t
				if finished == 1:
					first = t
		knocks += P.knock_all(states).size()
		t += DT
	var progress := []
	for st: P.MarbleState in states:
		progress.append("%d/%d" % [st.idx, c.path.size()])
	return {"finished": finished, "time": first if finished > 0 else -1.0, "last": last, "falls": falls, "knocks": knocks, "progress": progress}

func _hop_and_boost() -> void:
	print("[marble-test] hop and boost")
	var c := MarbleCourse.new()
	c.begin(Vector3(0, 10, 0), Vector3(0, 0, -1), 6.0, 6.0)
	c.boost(10.0, 6.0)
	c.flat(12.0, 6.0)
	c.done()
	var st := P.MarbleState.new()
	P.place(st, c, c.grid(0), 0)
	# Settle on ground first.
	for i in range(15):
		P.step(st, Vector2.ZERO, DT, c, i * DT)
	_check(st.grounded, "marble grounded before hop")
	# Hop lifts marble with EV_HOP and sets cooldown.
	P.step(st, Vector2.ZERO, DT, c, 0.3, P.BTN_HOP)
	_check((st.events & P.EV_HOP) != 0 and st.vel.y > 5.0 and st.hop_cd > 0.5, "BTN_HOP launches marble upward with cooldown")
	# Immediate second hop does not re-trigger while airborne / on cooldown.
	P.step(st, Vector2.ZERO, DT, c, 0.3 + DT, P.BTN_HOP)
	_check((st.events & P.EV_HOP) == 0, "BTN_HOP cannot double-jump in midair")
	# Speed-pad boost accelerates marble forward along -Z.
	var sb := P.MarbleState.new()
	P.place(sb, c, Vector3(0, 10.5, -8.0), 0)
	var boosted := false
	for i in range(30):
		P.step(sb, Vector2.ZERO, DT, c, i * DT)
		if (sb.events & P.EV_BOOST) != 0:
			boosted = true
	_check(boosted and sb.vel.z < -8.0, "speed-pad boost tile accelerates marble downhill/forward (vz %.2f)" % sb.vel.z)
