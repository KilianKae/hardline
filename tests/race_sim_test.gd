extends SceneTree
## Skidline's driving and bots, headless (no scene, no network):
##   $GODOT --headless --path . -s res://tests/race_sim_test.gd [-- --verbose]
## Checks that boosts stop at the boost top speed and higher mini-turbo
## tiers pay more, spin-outs end on the heading they were travelling, every
## bot skill laps every circuit (hard bots stay on the road and off the
## walls, normal and hard ones drift for mini-turbos, a harder bot is
## faster), bots steer round an oil slick on their line, and the medal
## reference lap runs. Exit code 1 on any failure, and on any SCRIPT ERROR
## logged while it runs (a runtime error stops only the function it is in,
## so the checks alone would miss it).

const DT := 1.0 / 60.0
const TRACKS := ["greenhill", "dunes", "frostbite", "neon", "harbor", "magma", "random:1", "random:42", "daily:2026-12-19"]

var _fails := 0
var _verbose := false
# Loaded at run time: these scripts use autoloads (Audio, Settings), which
# a -s script cannot see while it compiles.
var _car_s: GDScript
var _bot_s: GDScript
var _records_s: GDScript
var _items_s: GDScript

## Counts script errors logged on any thread.
class ErrorCatch extends Logger:
	var count := 0
	var first := ""
	var _lock := Mutex.new()
	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_SCRIPT:
			return
		_lock.lock()
		count += 1
		if first == "":
			first = "%s (%s:%d in %s)" % [rationale if rationale != "" else code, file, line, function]
		_lock.unlock()
	func _log_message(_message: String, _error: bool) -> void:
		pass

var _errors := ErrorCatch.new()

func _initialize() -> void:
	OS.add_logger(_errors)
	_verbose = "--verbose" in OS.get_cmdline_user_args()
	_car_s = load("res://scripts/race/car.gd")
	_bot_s = load("res://scripts/race/race_bot.gd")
	_records_s = load("res://scripts/race/race_records.gd")
	_items_s = load("res://scripts/race/race_items.gd")
	for sc: GDScript in [_car_s, _bot_s, _records_s, _items_s]:
		if sc == null or not sc.can_instantiate():
			print("[race-sim-test] FAIL: %s does not compile" % (sc.resource_path if sc != null else "a race script"))
			preload("res://tests/test_quit.gd").now(self, 1)
			return
	_boost()
	_mini_turbos()
	_spin_outs()
	_bot_laps()
	_catch_up()
	_oil_dodge()
	_reference_lap()
	_legacy_records()
	if _errors.count > 0:
		_fails += 1
		print("[race-sim-test] FAIL: %d SCRIPT ERRORs logged, the first: %s" % [_errors.count, _errors.first])
	OS.remove_logger(_errors)
	print("[race-sim-test] %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	preload("res://tests/test_quit.gd").now(self, 1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		print("  FAIL ", what)
	elif _verbose:
		print("  ok   ", what)

# --- Car physics ---------------------------------------------------------------------

func _boost() -> void:
	var cap := CarPhysics.MAX_SPEED * CarPhysics.BOOST_SPEED
	var c := CarPhysics.CarState.new()
	c.vel = Vector2(590, 0)
	c.boost = 1.4
	var inp := CarPhysics.CarInput.new()
	inp.throttle = 1.0
	var peak := 0.0
	for _k in range(240):
		CarPhysics.step(c, inp, DT)
		peak = maxf(peak, c.vel.length())
	_check(peak <= cap * 1.001, "a boost stops at the boost top speed (peak %.0f, cap %.0f)" % [peak, cap])
	_check(peak >= cap * 0.98, "a boost reaches the boost top speed (peak %.0f)" % peak)
	_check(c.vel.length() < CarPhysics.MAX_SPEED, "the boost fades back under top speed")

## Distance gained over 3 s by each mini-turbo tier, from cruising speed.
func _mini_turbos() -> void:
	var gains: Array[float] = []
	var base := _run_boost(0.0)
	for b: float in CarPhysics.DRIFT_BOOSTS:
		gains.append(_run_boost(b) - base)
	_check(gains[0] > 150.0, "a blue mini-turbo is worth having (+%.0f px)" % gains[0])
	_check(gains[1] > gains[0] * 1.25 and gains[2] > gains[1] * 1.25, "each spark tier pays clearly more (%s)" % str(gains))

func _run_boost(secs: float) -> float:
	var c := CarPhysics.CarState.new()
	c.vel = Vector2(560, 0)
	c.boost = secs
	var inp := CarPhysics.CarInput.new()
	inp.throttle = 1.0
	for _k in range(180):
		CarPhysics.step(c, inp, DT)
	return c.pos.x

func _spin_outs() -> void:
	for hard: bool in [false, true]:
		# Sliding: the nose 0.4 rad off the way the car is travelling.
		var c := CarPhysics.CarState.new()
		c.rot = 0.4
		c.vel = Vector2(560, 0)
		CarPhysics.spin_out(c, hard)
		var inp := CarPhysics.CarInput.new()
		var turned := 0.0
		var last := c.rot
		var guard := 0
		while c.spin > 0.0 and guard < 300:
			CarPhysics.step(c, inp, DT)
			turned += absf(wrapf(c.rot - last, -PI, PI))
			last = c.rot
			guard += 1
		var what := "rocket" if hard else "oil"
		_check(absf(wrapf(c.rot, -PI, PI)) < 0.05, "a %s spin ends facing the way it travelled (%.2f rad off)" % [what, c.rot])
		_check(turned > TAU * 0.9, "a %s spin goes all the way round (%.1f turns)" % [what, turned / TAU])

# --- Bots ----------------------------------------------------------------------------

## One bot's flying lap alone on `track`: time, seconds off the road, hard
## wall hits and mini-turbos fired.
func _bot_lap(track: RaceTrack, skill: int, race: Node) -> Dictionary:
	var car: Node2D = _car_s.new()
	car.race = race
	var g: Array = track.grid(0)
	car.st.pos = g[0]
	car.st.rot = g[1]
	car.tracker = RaceTrack.Tracker.new(track, float(g[2]))
	var bot: Object = _bot_s.new(car, skill)
	bot.lane = 0.0
	bot._phase = 0.0
	var out := {"lap": 0.0, "off": 0.0, "walls": 0, "turbos": 0, "car": car}
	var t := 0.0
	var lap_start := -1.0
	for _step in range(60 * 150):
		var inp: CarPhysics.CarInput = bot.think(DT, race, [])
		var before: int = car.tracker.crossings
		car.simulate(DT, inp, [], bot.top_mult())
		t += DT
		if car.tracker.crossings > before:
			if car.tracker.crossings == 2:
				lap_start = t
			elif car.tracker.crossings == 3:
				out.lap = t - lap_start
				break
		if lap_start < 0.0:
			continue
		if car.st.drift_boost_fired > 0:
			out.turbos += 1
		if car.st.wall_hit > 250.0:
			out.walls += 1
		car.st.wall_hit = 0.0
		if car.st.surface == CarPhysics.Surface.OFFROAD or car.st.surface == CarPhysics.Surface.MUD:
			out.off += DT
	car.free()
	out.erase("car")
	return out

func _bot_laps() -> void:
	var totals := [0.0, 0.0, 0.0]
	var turbos := [0, 0, 0]
	for id: String in TRACKS:
		var track := TrackDefs.build(id)
		var race := TestRace.new()
		race.track = track
		for skill in range(3):
			var r := _bot_lap(track, skill, race)
			if _verbose:
				print("    %s skill %d: lap %.2f off %.1fs walls %d turbos %d" % [id, skill, r.lap, r.off, r.walls, r.turbos])
			_check(r.lap > 0.0, "%s: a skill %d bot finishes a flying lap" % [id, skill])
			totals[skill] += float(r.lap)
			turbos[skill] += int(r.turbos)
			if skill == 2:
				_check(r.off < 1.2, "%s: the hard bot stays on the road (%.1f s off)" % [id, r.off])
				_check(r.walls <= 1, "%s: the hard bot keeps off the walls (%d hits)" % [id, r.walls])
		race.free()
	_check(totals[0] > totals[1] and totals[1] > totals[2], "harder bots are faster (laps %.1f / %.1f / %.1f s)" % totals)
	_check(turbos[0] == 0, "easy bots do not drift")
	_check(turbos[1] >= TRACKS.size() and turbos[2] >= TRACKS.size(), "normal and hard bots fire mini-turbos (%d, %d)" % [turbos[1], turbos[2]])

## An oil slick right where a hard bot would drive: it steers round it.
## Keeping a race: easy and normal bots well behind the best human speed
## up, all the way to the line; inside CATCH_GAP they get no help, and hard
## bots keep their old small catch-up.
func _catch_up() -> void:
	var rubber := func(skill: int, gap: float, progress: float) -> float:
		var car: Node2D = _car_s.new()
		var bot: Object = _bot_s.new(car, skill)
		for _i in range(600):
			bot.update_rubber(gap, progress)
		car.free()
		return float(bot.rubber)
	var far: float = _bot_s.CATCH_GAP + _bot_s.CATCH_SPAN
	var easy: float = rubber.call(0, far, 0.95)
	var normal: float = rubber.call(1, far, 0.95)
	_check(is_equal_approx(easy, 1.0 + _bot_s.CATCH_BOOST[0]), "an easy bot far behind speeds up, even on the last lap (x%.2f)" % easy)
	_check(easy * _bot_s.SKILL_SPEED[0] < normal * _bot_s.SKILL_SPEED[1], "a normal bot far behind is still quicker than an easy one")
	_check(is_equal_approx(rubber.call(0, float(_bot_s.CATCH_GAP) * 0.9, 0.5), 1.0), "no help for an easy bot within CATCH_GAP of you")
	_check(rubber.call(0, -3000.0, 0.5) < 1.0, "an easy bot well ahead still eases off")
	var hard: float = rubber.call(2, 3000.0, 0.5)
	_check(is_equal_approx(hard, 1.045), "hard bots keep their old catch-up (x%.3f)" % hard)

func _oil_dodge() -> void:
	var track := TrackDefs.build("greenhill")
	var race := TestRace.new()
	race.track = track
	var mark := track.length * 0.28
	# Where the bot goes without the slick.
	var spot := _drive_until(race, mark, Vector2.INF)
	var items: Node2D = _items_s.new()
	if items == null:
		_check(false, "race_items.gd loads")
		return
	var sd := track.project(spot, track.nearest(spot, -1))
	items.oils[1] = {"pos": spot, "owner": 99, "born": 0.0, "rot": 0.0, "s": sd.x, "d": sd.y}
	race.items = items
	var closest := _drive_until(race, mark + 300.0, spot)
	var hit_at: float = float(_items_s.OIL_RADIUS) + 14.0
	_check(closest.x > hit_at, "a hard bot steers round an oil slick on its line (closest %.0f px, hit under %.0f)" % [closest.x, hit_at])
	items.free()
	race.free()

## Drives a hard bot from the grid to race distance `s_end`. With `oil` not
## INF, returns Vector2(closest approach to it, 0); else where the car was
## when it passed s_end.
func _drive_until(race: Node, s_end: float, oil: Vector2) -> Vector2:
	var track: RaceTrack = race.track
	var car: Node2D = _car_s.new()
	car.race = race
	var g: Array = track.grid(0)
	car.st.pos = g[0]
	car.st.rot = g[1]
	car.tracker = RaceTrack.Tracker.new(track, float(g[2]))
	var bot: Object = _bot_s.new(car, 2)
	bot.lane = 0.0
	bot._phase = 0.0
	var closest := INF
	var at := Vector2.ZERO
	for _step in range(60 * 30):
		var inp: CarPhysics.CarInput = bot.think(DT, race, [])
		car.simulate(DT, inp, [], bot.top_mult())
		if oil != Vector2.INF:
			closest = minf(closest, car.st.pos.distance_to(oil))
		if car.tracker.crossings >= 1 and car.tracker.s >= s_end:
			at = car.st.pos
			break
	car.free()
	return Vector2(closest, 0.0) if oil != Vector2.INF else at

func _reference_lap() -> void:
	var track := TrackDefs.build("harbor")
	var ref: float = _records_s.reference_lap(track)
	_check(ref > 10.0 and absf(ref - track.length / 420.0) > 0.01, "the medal reference lap runs (%.2f s)" % ref)

## Records from older physics become legacy bests, keep their medal, and
## no longer stand as the PB; current ones stay.
func _legacy_records() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("best_lap", "dunes", 19.93)                        # before versioning
	cfg.set_value("best_lap", "harbor", 25.0)
	cfg.set_value("best_lap_physics", "harbor", int(_records_s.PHYSICS_VERSION))
	cfg.set_value("best_race", "dunes", 80.0)
	cfg.set_value("medal", "dunes", 1)
	_records_s._migrate(cfg)
	_check(not cfg.has_section_key("best_lap", "dunes"), "an old best lap is no longer the PB")
	_check(is_equal_approx(float(cfg.get_value("legacy_best_lap", "dunes", 0.0)), 19.93), "an old best lap is kept as a legacy best")
	_check(float(cfg.get_value("legacy_best_race", "dunes", 0.0)) == 80.0, "an old best race is kept as a legacy best")
	_check(int(cfg.get_value("medal", "dunes", -1)) == 1, "an earned medal is kept")
	_check(int(cfg.get_value("ghost_physics", "dunes", 0)) == 1, "the old ghost is marked as old")
	_check(float(cfg.get_value("best_lap", "harbor", 0.0)) == 25.0, "a current best lap stays")

## Stand-in race for bots driving alone (no effects, no network).
class TestRace extends Node:
	var track: RaceTrack
	var items: Node2D
	func fx_boost(_c: Variant) -> void: pass
	func fx_jump(_c: Variant) -> void: pass
	func fx_slip(_c: Variant) -> void: pass
	func fx_miniturbo(_c: Variant, _l: int) -> void: pass
	func fx_drift_level(_c: Variant, _l: int) -> void: pass
	func fx_land(_c: Variant) -> void: pass
	func fx_wall(_c: Variant, _s: float) -> void: pass
	func fx_bump(_c: Variant, _o: Variant, _s: float) -> void: pass
	func reset_car(c: Variant) -> void:
		var s: float = c.tracker.s
		c.st.pos = track.at(s, 0.0)
		c.st.rot = track.angle_at(s)
		c.st.vel = Vector2.ZERO
		c.stuck = 0.0
