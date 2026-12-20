extends SceneTree
## Pitline difficulty, headless: model players on every maze, driving the
## knobs the way people do, not the way the bots do.
##   $GODOT --headless --path . -s res://tests/pitline_feel_test.gd [-- options]
## The models (PitHuman): "keys novice" / "keys casual" / "keys expert"
## on a keyboard, "pad casual" on a gamepad, with rivals' jolts on.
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
var pad_gain := PitHuman.PAD_GAIN
## Falls per hole (--holes prints them as row,col: count).
var hole_falls := {}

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
	var models: Array[PitHuman] = [PitHuman.novice(), PitHuman.casual(), PitHuman.pad(), PitHuman.expert()]
	if "--probe" in OS.get_cmdline_user_args():
		var z := PitHuman.new("keys zero-lag", true, 0.0, 0.1)
		z.think = 0.017
		z.min_press = 0.0
		z.overhold = 0.0
		var zp := PitHuman.new("pad zero-lag", false, 0.0, 0.1, 0.0)
		zp.think = 0.017
		models = [z, zp]
	for m in models:
		m.pad_gain = pad_gain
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
	preload("res://tests/test_quit.gd").now(self, 0 if failures.is_empty() else 1)

func check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)

func _play_many(maze: PitMaze, m: PitHuman) -> Dictionary:
	var done := 0
	var total := 0.0
	var falls := 0
	var sinks := 0
	for seed in range(runs):
		var r := m.play(maze, seed, jolts)
		falls += int(r.falls)
		sinks += int(r.jolt_sinks)
		for h: int in r.sunk:
			var c := PitMaze.cell_of(maze.holes[h])
			var key := "%s %d,%d" % [maze.id, c.y, c.x]
			hole_falls[key] = int(hole_falls.get(key, 0)) + 1
		if float(r.time) > 0.0:
			done += 1
			total += float(r.time)
	return {"done": done, "avg": total / maxf(1, done), "falls": float(falls) / runs, "jolt_sinks": sinks}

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
