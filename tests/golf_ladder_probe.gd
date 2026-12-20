extends Node
## Bot levels against the human models (GolfJudge.CASUAL / GOOD): solo
## strokes per hole over generated holes, then the chance a person wins a
## 3-hole quick game against three bots of a level (ties for first count).
## Tune GolfBot.ANGLE_NOISE / POWER_NOISE with it. Needs the autoloads, so
## it is a scene (about 2.5 min):
##   $GODOT --headless --path . res://tests/golf_ladder_probe.tscn

const HOLES := 45
const RUNS := 4

func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var data: Array = []  # per hole: {name: [runs]}
	var themes: Array = GolfGen.THEMES.keys()
	var t0 := Time.get_ticks_msec()
	for k in range(HOLES):
		var sd := 7000 + k
		var want: int = [2, 3, 3, 4][k % 4]
		var theme: String = themes[k % themes.size()]
		var r := GolfJudge.plan_hole(sd, 0, theme, want, [])
		if bool(r.fallback):
			continue
		var d := GolfGen.make(sd, 0, int(r.attempt), theme, want)
		var h := GolfHole.build("gen", d)
		h.par = int(r.par); h.limit = int(r.limit); h.time_limit = float(r.time)
		var f := GolfField.new(h)
		var row := {"par": h.par}
		for who in ["easy", "normal", "hard", "casual", "good"]:
			var s: Array = []
			for i in range(RUNS):
				s.append(_play(h, f, who, sd * 31 + i * 7))
			row[who] = s
		data.append(row)
	print("[golf-ladder-probe] %d holes in %d s" % [data.size(), (Time.get_ticks_msec() - t0) / 1000])
	for who in ["easy", "normal", "hard", "casual", "good"]:
		var tot := 0.0
		var n := 0
		for row: Dictionary in data:
			for v: int in row[who]:
				tot += v - int(row.par)
				n += 1
		print("[golf-ladder-probe] %s: %+.2f vs par per hole" % [who, tot / n])
	# Win chance: 3-hole matches, human vs 3 bots (ties for first count as a win).
	for human in ["casual", "good"]:
		for lvl in ["easy", "normal", "hard"]:
			var wins := 0
			var games := 4000
			for _g in range(games):
				var mine := 0
				var bots := [0, 0, 0]
				for _h in range(3):
					var row: Dictionary = data[rng.randi() % data.size()]
					mine += int((row[human] as Array).pick_random())
					for b in range(3):
						bots[b] += int((row[lvl] as Array).pick_random())
				if mine <= bots.min():
					wins += 1
			print("[golf-ladder-probe] %s vs 3 %s bots: wins %.0f%%" % [human, lvl, 100.0 * wins / games])
	preload("res://tests/test_quit.gd").now(get_tree())

func _play(h: GolfHole, field: GolfField, who: String, seed_v: int) -> int:
	var sim := GolfSim.new(h)
	sim.open = true
	sim.add_ball(1)
	var m: GolfBot
	match who:
		"easy": m = GolfBot.new(1, 0, seed_v)
		"normal": m = GolfBot.new(1, 1, seed_v)
		"hard": m = GolfBot.new(1, 2, seed_v)
		"casual": m = GolfJudge.Model.new(1, GolfJudge.CASUAL, seed_v)
		"good": m = GolfJudge.Model.new(1, GolfJudge.GOOD, seed_v)
	var t := 0.0
	while t < h.time_limit and not sim.all_done():
		var shot := m.think(sim, field, 1.0 / 30.0, 1000000)
		if not shot.is_empty():
			sim.shoot(1, float(shot[0]), float(shot[1]))
		sim.step(1.0 / 30.0)
		sim.drain_events()
		t += 1.0 / 30.0
	if not sim.all_done():
		sim.time_out()
	return sim.score_of(1)
