extends SceneTree
## Arcline's rules, headless:
##
##   $GODOT --headless --path . -s res://tests/artillery_sim_test.gd
##
## Terrain cuts settle (a cut never raises ground, the dirt above a cave
## falls), cannons fall and take fall damage, every shell type resolves,
## replaying a record's cuts on a copy of the terrain gives the host's
## terrain exactly, and bot duels end with a winner. Prints `[arc-sim]`
## lines; exit code 1 on failure.

var failures: Array[String] = []

func _initialize() -> void:
	_cut_settles()
	_falls()
	_shells_and_replay()
	_bots()
	print("[arc-sim] passed=%s failed=%d %s" % [str(failures.is_empty()), failures.size(), "; ".join(failures.slice(0, 8))])
	preload("res://tests/test_quit.gd").now(self, 0 if failures.is_empty() else 1)

func _check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)

func _flat(w := 1920.0, y := 700.0) -> ArcSim:
	var s := ArcSim.new()
	s.width = w
	s.top.resize(int(w / ArcSim.COL))
	s.top.fill(y)
	return s

func _cut_settles() -> void:
	var s := _flat()
	s.cut(Vector2(500, 700), 40.0)
	_check(absf(s.surface(500) - 740.0) < 0.5, "surface blast digs a bowl as deep as the radius (%f)" % s.surface(500))
	_check(is_equal_approx(s.surface(600), 700.0), "outside the blast untouched")
	# A cave deep inside: the ground above sinks by the hole's height.
	s.cut(Vector2(900, 850), 30.0)
	_check(absf(s.surface(900) - 760.0) < 0.5, "buried cut caves in (%f)" % s.surface(900))
	# Never below the bedrock.
	for i in range(40):
		s.cut(Vector2(1300, 1000), 60.0)
	_check(s.surface(1300) <= ArcSim.BEDROCK + 0.01, "bedrock holds")

func _falls() -> void:
	var s := _flat()
	s.place([0, 1])
	var c := s.cannon(0)
	var hp := c.hp
	var y0 := c.y
	# Undermine it from deep below: no blast damage, only the drop.
	s._events = []
	s._stats = {"damage": {}, "kills": {}, "self": 0}
	s._blast(0.0, Vector2(c.x, y0 + 160.0), ArcSim.Shell.DIGGER, 1, false)
	_check(c.y > y0 + 40.0, "undermined cannon fell (%f -> %f)" % [y0, c.y])
	_check(c.hp < hp, "the fall hurt (%d)" % c.hp)

## Every weapon on every style, one after the other in one battle, so mines and
## sentries left by one meet the next. A peer's copy, fed only the record's
## events, must end with the host's ground, cannons and gadgets.
func _shells_and_replay() -> void:
	for kind in range(ArcSim.Shell.size()):
		for style in range(4):
			var s := ArcSim.new()
			s.generate(1234 + style * 7 + kind, style, 1920.0)
			s.place([0, 1, 2])
			s.wind = 3.0
			s.heat = 1.0 + 0.5 * (style % 3)
			for shot in range(3):
				var k := kind if shot != 1 else (ArcSim.Shell.MINE if style % 2 == 0 else ArcSim.Shell.SENTRY)
				var seat := shot
				if not s.cannon(seat).alive:
					continue
				_fire_and_replay(s, seat, k, style, shot == 0)

func _fire_and_replay(s: ArcSim, seat: int, kind: int, style: int, first: bool) -> void:
	var c := s.cannon(seat)
	var label := "%s style %d" % [ArcSim.SHELL_NAMES[kind], style]
	var peer := s.clone()
	var ammo := c.ammo[kind]
	var t0 := Time.get_ticks_usec()
	var rec := s.fire(seat, 60.0 if c.x < 960.0 else 120.0, 70.0, kind)
	var us := Time.get_ticks_usec() - t0
	_check(not rec.is_empty() and int(rec.shell) == kind, "%s fired" % label)
	if ammo > 0:
		_check(c.ammo[kind] == ammo - 1, "%s used a round" % label)
	var cuts := 0
	var last := -1.0
	for e: Array in rec.events:
		_check(float(e[0]) >= last, "%s events in time order" % label)
		last = float(e[0])
		peer.apply_event(e)
		if int(e[1]) in [ArcSim.Ev.BOOM, ArcSim.Ev.DIG]:
			cuts += 1
	_check(peer.top == s.top, "replayed ground matches (%s)" % label)
	for o in s.cannons:
		var q := peer.cannon(o.seat)
		_check(q.hp == o.hp and q.alive == o.alive, "replayed health matches (%s seat %d: %d, %d)" % [label, o.seat, q.hp, o.hp])
		_check(absf(q.x - o.x) < 0.2 and absf(q.y - o.y) < 0.2, "replayed place matches (%s seat %d: %.1f,%.1f / %.1f,%.1f)" % [label, o.seat, q.x, q.y, o.x, o.y])
		_check(absf(o.y - s.rest_y(o.x)) < 1.0, "%s: seat %d stands on the ground (%.1f / %.1f)" % [label, o.seat, o.y, s.rest_y(o.x)])
	var ids := func(sim: ArcSim) -> Array: return sim.props.map(func(p: ArcSim.FieldProp) -> int: return p.id)
	_check(ids.call(peer) == ids.call(s), "replayed gadgets match (%s)" % label)
	_check(float(rec.duration) > 0.0 and float(rec.duration) < ArcSim.MAX_FLIGHT + 3.0, "duration sane %f (%s)" % [float(rec.duration), label])
	if kind == ArcSim.Shell.CLUSTER:
		_check((rec.segs as Array).size() >= 1 + ArcSim.BOMBLETS or cuts == 1, "scatter split (%d segs)" % (rec.segs as Array).size())
	var bytes := var_to_bytes(rec).size()
	_check(bytes < 24000, "record stays small (%s: %d bytes)" % [label, bytes])
	if style == 0 and first:
		print("[arc-sim] %s: %d segs, %d events, %d cuts, %.2fs, dealt %d, %d bytes, %d us" % [
			ArcSim.SHELL_NAMES[kind], (rec.segs as Array).size(), (rec.events as Array).size(), cuts, float(rec.duration), int(rec.dealt), bytes, us])

func _bots() -> void:
	var by_n := {}
	var shells := []
	shells.resize(ArcSim.Shell.size())
	shells.fill(0)
	var dmg := {"blast": 0, "fall": 0, "self": 0}
	var hits := 0
	var shots := 0
	var think_ms := 0.0
	var worst_ms := 0.0
	var games := [[2, 2], [2, 1], [2, 0], [3, 1], [4, 2], [4, 1], [8, 1], [8, 2]]
	for g in range(games.size()):
		var n: int = games[g][0]
		var skill: int = games[g][1]
		var s := ArcSim.new()
		s.generate(900 + g * 13, g % 4, 1920.0 if n <= 4 else 2560.0)
		var order: Array = []
		for k in range(n):
			order.append(k)
		s.place(order)
		s.roll_wind(true)
		var bots: Array[ArcBot] = []
		for k in range(n):
			bots.append(ArcBot.new(k, skill, 77 + g * 10 + k))
		var turn := 0
		var seat := 0
		var sunk := 0
		while s.alive_count() > 1 and turn < 160:
			var c := s.cannon(seat)
			if c.alive and turn >= ArcSim.flood_turns(n):
				sunk += s.rise().size()
			if c.alive and s.alive_count() > 1 and c.alive:
				var b := bots[seat]
				var t0 := Time.get_ticks_usec()
				b.begin(s)
				var frames := 0
				while not b.ready and frames < 2000:
					var f0 := Time.get_ticks_usec()
					b.think(1.0 / 60.0)
					worst_ms = maxf(worst_ms, (Time.get_ticks_usec() - f0) / 1000.0)
					frames += 1
				think_ms += (Time.get_ticks_usec() - t0) / 1000.0
				var rec := s.fire(seat, b.angle, b.power, b.shell)
				shells[int(rec.shell)] += 1
				shots += 1
				if int(rec.dealt) > 0:
					hits += 1
				for e: Array in rec.events:
					if int(e[1]) == ArcSim.Ev.DAMAGE:
						if int(e[2]) == seat:
							dmg.self += int(e[5])
						elif float(e[6]) > 0.5:
							dmg.fall += int(e[5])
						else:
							dmg.blast += int(e[5])
				turn += 1
				s.roll_wind()
			seat = (seat + 1) % n
		_check(s.alive_count() <= 1, "bot game %d (%d cannons) ended (turns %d)" % [g, n, turn])
		_check(turn <= ArcSim.flood_turns(n) + 30, "the flood ends a stalemate (%d turns, %d cannons)" % [turn, n])
		var key := "%d cannons skill %d" % [n, skill]
		by_n[key] = "%d turns, %d sunk" % [turn, sunk]
	print("[arc-sim] turns per round: %s" % str(by_n))
	print("[arc-sim] bots: hit rate %.0f%%, shells %s, damage %s, think %.1f ms/turn, slowest frame %.1f ms" % [
		100.0 * hits / maxf(1, shots), str(shells), str(dmg), think_ms / maxf(1, shots), worst_ms])
