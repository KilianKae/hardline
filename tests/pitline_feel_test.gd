extends SceneTree
## Pitline difficulty, headless: model players on every maze, driving the
## knobs the way people do, not the way the bots do.
##   $GODOT --headless --path . -s res://tests/pitline_feel_test.gd [-- options]
## - "keys novice" / "keys casual" / "keys expert": a keyboard player. Each
##   axis is a key held or not (through PitLocal.key_knobs, so the knob leans
##   while held and springs back), decided from what they saw a reaction time
##   ago (partly seeing where the ball is heading), held for at least a short
##   press, with now and then a press held too long.
## - "pad casual": a gamepad player. The stick sets the lean directly, with
##   the same reaction time, a gentle hand and a shaky one.
## Each aims for a point ahead on the racing line at a speed they trust,
## slower near holes and bends (the line's care), and leans to close the gap
## between that velocity and the ball's. Rivals' jolts (one every 3-7 s) are
## on, like a race.
## Prints finish rate (within 120 s), average time and falls per maze, and
## fails if the first maze is not easy (a casual keyboard player finishes it
## nearly every time, falling at most once a run on average) or if a jolt
## ever knocks a resting ball beside a hole into it.
## Options: --runs=<n> (12), --maze=<id>, --no-jolts, --holes (falls per
## hole), --probe (zero-lag models: the controller itself works), and for
## tuning --air=<1/s>, --knob-speed=<1/s>, --knob-return=<1/s>, --pad-gain=<k>.

var failures: Array[String] = []
var runs := 12
var jolts := true
var only := ""
var pad_gain := 4.0
## Falls per hole (--holes prints them as row,col: count).
var hole_falls := {}

class Model:
	var name := ""
	var keys := true
	var react := 0.2
	var think := 0.1
	var vmax := 0.1
	var min_press := 0.08
	var dead := 0.02
	var overhold := 0.1
	var shaky := 0.1
	var look := 0.02
	## How much of their own reaction time they see ahead (0..1).
	var predict := 0.8

	func _init(p_name: String, p_keys: bool, p_react: float, p_vmax: float, p_shaky := 0.1) -> void:
		name = p_name
		keys = p_keys
		react = p_react
		vmax = p_vmax
		shaky = p_shaky

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--runs="):
			runs = maxi(1, a.substr(7).to_int())
		elif a.begins_with("--knob-speed="):
			PitLocal.KNOB_SPEED = a.get_slice("=", 1).to_float()
		elif a.begins_with("--knob-return="):
			PitLocal.KNOB_RETURN = a.get_slice("=", 1).to_float()
		elif a.begins_with("--air="):
			PitSim.AIR = a.get_slice("=", 1).to_float()
		elif a.begins_with("--pad-gain="):
			pad_gain = a.get_slice("=", 1).to_float()
		elif a == "--no-jolts":
			jolts = false
		elif a.begins_with("--maze="):
			only = a.substr(7)
	var models: Array[Model] = [
		_m("keys novice", true, 0.26, 0.07, 0.1, 0.6),
		_m("keys casual", true, 0.2, 0.1, 0.1, 0.8),
		_m("pad casual", false, 0.2, 0.1, 0.12, 0.8),
		_m("keys expert", true, 0.15, 0.13, 0.1, 1.0),
	]
	if "--probe" in OS.get_cmdline_user_args():
		var z := Model.new("keys zero-lag", true, 0.0, 0.1)
		z.think = 0.017
		z.min_press = 0.0
		z.overhold = 0.0
		var zp := Model.new("pad zero-lag", false, 0.0, 0.1, 0.0)
		zp.think = 0.017
		models = [z, zp]
	var stats := {}
	for id: String in PitMazes.ids():
		if only != "" and id != only:
			continue
		for m in models:
			var r := _play_many(PitMazes.get_maze(id), m)
			stats[id + "/" + m.name] = r
			print("[pitline-feel] %-11s on %-10s finished %2d/%d  avg %5.1f s  falls/run %.2f  jolt-sinks %d" % [m.name, id, r.done, runs, r.avg, r.falls, r.jolt_sinks])
	var first: Dictionary = stats.get(PitMazes.ORDER[0] + "/keys casual", {"done": runs, "falls": 0.0})
	check(first.done >= runs - 1, "first maze: casual keys finished only %d/%d" % [first.done, runs])
	check(first.falls <= 1.0, "first maze: casual keys fall %.2f times a run" % first.falls)
	if "--holes" in OS.get_cmdline_user_args():
		var keys := hole_falls.keys()
		keys.sort_custom(func(a: String, b: String) -> bool: return int(hole_falls[a]) > int(hole_falls[b]))
		for k: String in keys:
			print("[pitline-feel] falls at %s: %d" % [k, int(hole_falls[k])])
	_idle_jolts()
	if failures.is_empty():
		print("[pitline-feel] all passed")
	else:
		for f in failures:
			print("[pitline-feel] FAIL: ", f)
	quit(0 if failures.is_empty() else 1)

static func _m(n: String, k: bool, react: float, vmax: float, shaky: float, predict: float) -> Model:
	var m := Model.new(n, k, react, vmax, shaky)
	m.predict = predict
	return m

func check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)

func _play_many(maze: PitMaze, m: Model) -> Dictionary:
	var done := 0
	var total := 0.0
	var falls := 0
	var sinks := 0
	for seed in range(runs):
		var r := _play(maze, m, seed)
		falls += int(r[1])
		sinks += int(r[2])
		if float(r[0]) > 0.0:
			done += 1
			total += float(r[0])
	return {"done": done, "avg": total / maxf(1, done), "falls": float(falls) / runs, "jolt_sinks": sinks}

## One run: [finish time or 0, falls, falls within 1 s of a jolt while idle].
func _play(maze: PitMaze, m: Model, seed: int) -> Array:
	var sim := PitSim.new(maze, 1000 + seed)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77 + seed * 13
	sim.release()
	var dt := 1.0 / 60.0
	var t := 0.0
	var knob := Vector2.ZERO
	var keys := Vector2.ZERO
	var held := Vector2.ZERO  # how long each key has been in its state
	var plan: Array = []  # [apply_at, decision]
	var next_think := 0.0
	var next_jolt := rng.randf_range(3.0, 7.0)
	var idle_jolt := -10.0
	var jolt_sinks := 0
	while t < 120.0 and sim.state != PitSim.State.DONE:
		if t >= next_think:
			next_think = t + m.think * rng.randf_range(0.8, 1.2)
			plan.append([t + m.react * rng.randf_range(0.8, 1.25), _decide(sim, m, rng)])
		while not plan.is_empty() and float(plan[0][0]) <= t:
			var want: Vector2 = plan.pop_front()[1]
			if m.keys:
				for k in range(2):
					var w := signf(want[k]) if absf(want[k]) > m.dead else 0.0
					# A press lasts at least min_press; now and then too long.
					if w != keys[k] and held[k] >= m.min_press:
						if keys[k] != 0.0 and rng.randf() < m.overhold:
							continue
						keys[k] = w
						held[k] = 0.0
			else:
				var stick := (want * pad_gain).clamp(Vector2(-1, -1), Vector2(1, 1))
				stick += Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * m.shaky
				keys = stick.clamp(Vector2(-1, -1), Vector2(1, 1))
		held += Vector2(dt, dt)
		if m.keys:
			knob = PitLocal.key_knobs(knob, keys, false, dt)
		else:
			knob = keys
		if sim.state != PitSim.State.ROLL:
			knob = Vector2.ZERO
			keys = Vector2.ZERO
			plan.clear()
		sim.input = knob
		if jolts and t >= next_jolt:
			next_jolt = t + rng.randf_range(3.0, 7.0)
			sim.jolt()
			if knob.length() < 0.05:
				idle_jolt = t
		var falls_before := sim.falls
		sim.advance(dt)
		if sim.falls > falls_before:
			var c := PitMaze.cell_of(maze.holes[sim.sink_hole])
			var key := "%s %d,%d" % [maze.id, c.y, c.x]
			hole_falls[key] = int(hole_falls.get(key, 0)) + 1
		if sim.falls > falls_before and t - idle_jolt < 1.5:
			jolt_sinks += 1
		t += dt
	return [sim.finish_time if sim.state == PitSim.State.DONE else 0.0, sim.falls, jolt_sinks]

## The velocity change the player wants now (board metres per second).
func _decide(sim: PitSim, m: Model, rng: RandomNumberGenerator) -> Vector2:
	if sim.state != PitSim.State.ROLL:
		return Vector2.ZERO
	var maze := sim.maze
	var speed := sim.vel.length()
	var target := maze.point_at(sim.path_s + m.look + speed * 0.25, sim._path_i)
	var care := maze.care_at(sim.path_s + m.look, sim._path_i)
	# People see where the ball is heading and steer for that, partly.
	var g := PitSim.local_gravity(sim.tilt)
	var a := Vector2(g.x, g.z) * PitSim.ROLL
	var ahead := m.react * m.predict
	var p := sim.pos + sim.vel * ahead + a * (0.5 * ahead * ahead)
	var v := sim.vel + a * ahead
	var to := target - p
	var want := Vector2.ZERO
	if to.length() > 0.001:
		want = to.normalized() * minf(m.vmax * care * rng.randf_range(0.85, 1.15), to.length() * 4.0 + 0.015)
	return want - v

## A ball at rest that nobody steers, next to a hole, on a level board:
## no jolt may knock it in.
func _idle_jolts() -> void:
	var sank := 0
	var tries := 0
	for id: String in PitMazes.ids():
		var maze := PitMazes.get_maze(id)
		for h in range(maze.holes.size() - 1):
			for a in range(8):
				var at := maze.holes[h] + Vector2.from_angle(a * TAU / 8.0) * (PitMaze.HOLE_R + 0.0015)
				if not _open(maze, at):
					continue
				var s := PitSim.new(maze, h * 8 + a)
				s.practice()
				s.pos = at
				s.step(PitSim.STEP)
				for j in range(3):
					s.jolt()
					for i in range(240):
						s.step(PitSim.STEP)
				tries += 1
				if s.falls > 0 or s.state != PitSim.State.ROLL:
					sank += 1
	print("[pitline-feel] idle balls beside holes, 3 jolts each: %d of %d knocked in" % [sank, tries])
	check(sank == 0, "jolts knocked %d idle balls into holes" % sank)

static func _open(maze: PitMaze, p: Vector2) -> bool:
	var c := PitMaze.cell_of(p)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if maze.is_wall(c.x + dx, c.y + dy):
				var lo := Vector2((c.x + dx) * PitMaze.CELL - PitMaze.W * 0.5, (c.y + dy) * PitMaze.CELL - PitMaze.H * 0.5)
				if p.clamp(lo, lo + Vector2(PitMaze.CELL, PitMaze.CELL)).distance_to(p) < PitSim.BALL_R:
					return false
	return true
