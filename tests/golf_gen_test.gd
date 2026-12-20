extends SceneTree
## Puttline's hole generator and judge, headless:
##   - the same seed lays out the same hole (twice over, and as a client
##     rebuilds it from the host's wire plan: same geometry hash)
##   - a different seed, index or attempt lays out a different one
##   - wanted pars: 9 holes mix 2s, 3s and 4s and never open on a par 4
##   - laid-out holes pass the static checks and build into GolfHoles
##   - the judge: a whole quick course is judged, every hole within par 2-4,
##     ready, and rebuilt on a client to the same hash; a classic plan
##     round-trips too
##   - laying out a hole is quick (the judge's test play is the slow part,
##     and runs in the background)
## Exit code 1 on any failure.
##   $GODOT --headless --path . -s res://tests/golf_gen_test.gd
##   (-- --golf-seeds=N to statically check N seeds, default 60)

var _fails := 0

func _init() -> void:
	var n := 60
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--golf-seeds="):
			n = a.get_slice("=", 1).to_int()
	_determinism()
	_wants()
	_static(n)
	_judged_course()
	_classic_wire()
	print("[golf-gen-test] %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))
	preload("res://tests/test_quit.gd").now(self, 1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		print("[golf-gen-test] FAIL: " + what)

func _hash_of(seed: int, i: int, attempt: int, theme: String, want: int) -> int:
	return GolfJudge.geo_hash(GolfHole.build("t", GolfGen.make(seed, i, attempt, theme, want)))

func _determinism() -> void:
	for s in [1, 42, 777, 123456]:
		var th := GolfGen.theme_for(s)
		var a := _hash_of(s, 2, 0, th, 3)
		_check(a == _hash_of(s, 2, 0, th, 3), "seed %d: same seed, same hole" % s)
		_check(a != _hash_of(s + 1, 2, 0, th, 3), "seed %d: next seed differs" % s)
		_check(a != _hash_of(s, 3, 0, th, 3), "seed %d: next hole differs" % s)
		_check(a != _hash_of(s, 2, 1, th, 3), "seed %d: next attempt differs" % s)
	_check(GolfGen.hole_seed(5, 1, 0) != GolfGen.hole_seed(5, 0, 1), "hole seeds do not collide on index/attempt")

func _wants() -> void:
	var pars := {2: 0, 3: 0, 4: 0}
	for s in range(1, 101):
		var w := GolfGen.wants(s, 9)
		_check(w.size() == 9, "9 wanted pars")
		_check(int(w[0]) != 4, "seed %d opens on a par 4" % s)
		for p in w:
			pars[int(p)] = int(pars.get(int(p), 0)) + 1
		var q := GolfGen.wants(s, 3)
		_check(q.size() == 3, "3 wanted pars for a quick game")
	_check(pars[2] > 0 and pars[3] > pars[2] and pars[4] > 0, "the par mix is mostly 3s, with 2s and 4s: %s" % str(pars))
	var themes := {}
	for s in range(1, 60):
		themes[GolfGen.theme_for(s)] = true
	_check(themes.size() == GolfGen.THEMES.size(), "every theme comes up: %s" % str(themes.keys()))

func _static(n: int) -> void:
	var t0 := Time.get_ticks_usec()
	var made := 0
	var passed := 0
	var shapes := {}
	var feats := {}
	for s in range(1, n + 1):
		var th := GolfGen.theme_for(s)
		var wants := GolfGen.wants(s, 9)
		for i in range(9):
			var d := GolfGen.make(s, i, 0, th, int(wants[i]))
			made += 1
			var h := GolfHole.build("t", d)
			_check(h != null and h.green.size() > 0, "seed %d hole %d builds" % [s, i])
			if GolfJudge.check(h) == "":
				passed += 1
			shapes[str(d.shape)] = true
			for f: String in d.features:
				feats[f] = true
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[golf-gen-test] %d holes laid out in %.0f ms (%.2f ms each); %d%% pass the static checks; shapes %s; features %s" % [
		made, ms, ms / made, int(100.0 * passed / made), shapes.keys(), feats.keys()])
	# Layout, build and the static checks (route search included). The judge's
	# test play is the slow part, and runs in the background.
	_check(ms / made < 150.0, "laying out and checking a hole takes under 150 ms (%.2f)" % (ms / made))
	_check(float(passed) / made > 0.6, "most layouts pass the static checks (%d/%d)" % [passed, made])
	_check(shapes.size() >= 7, "at least 7 route shapes come up (%d)" % shapes.size())
	_check(feats.size() >= 10, "at least 10 kinds of feature come up (%d)" % feats.size())

func _judged_course() -> void:
	var t0 := Time.get_ticks_msec()
	var host := GolfPlan.generated(2024, true)
	host.prepare_now()
	var ms := Time.get_ticks_msec() - t0
	print("[golf-gen-test] quick course judged in %d ms" % ms)
	for l: String in host.take_log():
		print("  " + l)
	var client := GolfPlan.from_wire(JSON.parse_string(JSON.stringify(host.to_wire())) as Dictionary)
	_check(client.same_course(host), "the client plan is the host's course")
	for i in range(host.count):
		_check(host.ready(i), "hole %d is ready" % i)
		var p := host.par(i)
		_check(p >= 2 and p <= 4, "hole %d par %d is 2-4" % [i, p])
		var hh := host.build(i)
		var ch := client.build(i)
		_check(hh != null and ch != null, "hole %d builds on both" % i)
		if hh != null and ch != null:
			var a := GolfJudge.geo_hash(hh)
			_check(a == GolfJudge.geo_hash(ch), "hole %d: client geometry hash matches the host" % i)
			_check(a == int(host.entry(i).hash), "hole %d: the hash on the wire is the built hole's" % i)
			_check(ch.par == hh.par and ch.limit == hh.limit and ch.name == hh.name, "hole %d: par, limit and name agree" % i)
	# Through Godot's own message encoding too (what ENet carries).
	var bytes := var_to_bytes(host.to_wire())
	var back := GolfPlan.from_wire(bytes_to_var(bytes) as Dictionary)
	_check(back.same_course(host) and back.ready_count() == host.count, "the plan survives var_to_bytes")

func _classic_wire() -> void:
	var p := GolfPlan.classic("pier", false)
	_check(p.count == 9 and not p.is_generated(), "the classic course is 9 hand-made holes")
	var back := GolfPlan.from_wire(bytes_to_var(var_to_bytes(p.to_wire())) as Dictionary)
	for i in range(p.count):
		_check(back.ready(i) and GolfJudge.geo_hash(back.build(i)) == GolfJudge.geo_hash(p.build(i)), "classic hole %d round-trips" % i)
	var q := GolfPlan.classic("pier", true)
	_check(q.count == 3, "classic quick is 3 holes")
