class_name RaceRecords
extends RefCounted
## Personal bests, medals and best-lap ghosts per track (this machine only).
##
## Medal times come from the track itself: the hard bot's flying lap,
## simulated offline with the real car physics (`reference_lap`), is the
## AUTHOR time; GOLD, SILVER and BRONZE are 4 %, 13 % and 30 % slower. The
## reference is cached per track and physics version. Ghosts are the best
## lap's samples (20 per second) saved as bytes in user://race_ghosts/.
## Automated test runs never write anything. Paint jobs unlock from these
## records: races finished, wins, Time Trial medals and cup wins.
##
## Records carry the physics version they were driven with. When the
## handling changes (PHYSICS_VERSION), older best laps and race times are
## kept as "legacy" bests (shown as "old best"), so they neither vanish nor
## stand as unbeatable targets: the current-physics best starts afresh, and
## an old best stops being shown once a new one beats it. Old ghosts are
## not replayed. Medals once earned are kept (and so are the paints they
## unlocked).

const PATH := "user://race_records.cfg"
const GHOST_DIR := "user://race_ghosts/"
## Bump when the car physics change (old reference laps go stale).
const PHYSICS_VERSION := 3
const MEDALS := ["AUTHOR", "GOLD", "SILVER", "BRONZE"]
const MEDAL_FACTORS := [1.0, 1.04, 1.13, 1.30]
const MEDAL_COLORS := [Color("#3ae0d8"), Color("#ffc93a"), Color("#d7dde8"), Color("#d08a4e")]
const GHOST_RATE := 20.0
## What unlocks each paint job (RaceCar.PAINTS): [kind, count].
const PAINT_GOALS := [["", 0], ["", 0], ["races", 3], ["wins", 1], ["wins", 5], ["gold", 3], ["author", 1], ["cups", 1]]

static var _cfg: ConfigFile

static func _load() -> ConfigFile:
	if _cfg == null:
		_cfg = ConfigFile.new()
		_cfg.load(PATH)
		_migrate(_cfg)
	return _cfg

## Moves bests from older physics to the legacy sections, keeping the medals
## they had earned (judged by their own physics' reference).
static func _migrate(cfg: ConfigFile) -> void:
	for kind: String in ["best_lap", "best_race"]:
		if not cfg.has_section(kind):
			continue
		for id: String in cfg.get_section_keys(kind):
			# A generated id laid out by an older generator is another road:
			# its best and ghost go (medals and wins stay).
			if TrackDefs.generated(id) and int(cfg.get_value(kind + "_layout", id, 1)) < TrackDefs.GEN_VERSION:
				cfg.erase_section_key(kind, id)
				for extra: String in [kind + "_physics", kind + "_layout"]:
					if cfg.has_section_key(extra, id):
						cfg.erase_section_key(extra, id)
				cfg.set_value("ghost_physics", id, 0)
				continue
			var ver := int(cfg.get_value(kind + "_physics", id, 1))
			if ver >= PHYSICS_VERSION:
				continue
			var t := float(cfg.get_value(kind, id, 0.0))
			if kind == "best_lap":
				var m := cached_medal(id, t, ver)
				var had := int(cfg.get_value("medal", id, -1))
				if m >= 0 and (had < 0 or m < had):
					cfg.set_value("medal", id, m)
				cfg.set_value("ghost_physics", id, ver)
			var old := float(cfg.get_value("legacy_" + kind, id, 0.0))
			if t > 0.0 and (old <= 0.0 or t < old):
				cfg.set_value("legacy_" + kind, id, t)
			cfg.erase_section_key(kind, id)
			if cfg.has_section_key(kind + "_physics", id):
				cfg.erase_section_key(kind + "_physics", id)

static func _save() -> void:
	if Settings.automated():
		return
	_load().save(PATH)

## The best lap with the current physics (0 if none yet).
static func best_lap(track_id: String) -> float:
	return float(_load().get_value("best_lap", track_id, 0.0))

static func best_race(track_id: String) -> float:
	return float(_load().get_value("best_race", track_id, 0.0))

## A best lap from older physics not beaten since (0 if none).
static func legacy_lap(track_id: String) -> float:
	var old := float(_load().get_value("legacy_best_lap", track_id, 0.0))
	var now := best_lap(track_id)
	return old if old > 0.0 and (now <= 0.0 or now > old) else 0.0

## One line for menus and the HUD: "Best lap 0:21.30", "Old best 0:19.93
## (old handling)" or "No lap yet".
static func lap_line(track_id: String) -> String:
	var now := best_lap(track_id)
	var old := legacy_lap(track_id)
	var parts: Array = []
	if now > 0.0:
		parts.append("Best lap %s" % RaceHud.clock(now))
	if old > 0.0:
		parts.append("Old best %s (old handling)" % RaceHud.clock(old))
	return "  ·  ".join(parts) if not parts.is_empty() else "No lap yet"

## The best medal ever earned on a track (-1 for none).
static func medal(track_id: String) -> int:
	var had := int(_load().get_value("medal", track_id, -1))
	var now := cached_medal(track_id, best_lap(track_id))
	if now >= 0 and (had < 0 or now < had):
		return now
	return had

static func wins(track_id: String) -> int:
	return int(_load().get_value("wins", track_id, 0))

## Records a lap; true when it is a new personal best.
static func submit_lap(track_id: String, time: float) -> bool:
	var old := best_lap(track_id)
	if old > 0.0 and time >= old:
		return false
	_load().set_value("best_lap", track_id, time)
	_load().set_value("best_lap_physics", track_id, PHYSICS_VERSION)
	if TrackDefs.generated(track_id):
		_load().set_value("best_lap_layout", track_id, TrackDefs.GEN_VERSION)
	var m := cached_medal(track_id, time)
	var had := int(_load().get_value("medal", track_id, -1))
	if m >= 0 and (had < 0 or m < had):
		_load().set_value("medal", track_id, m)
	_save()
	return true

static func submit_race(track_id: String, time: float, place: int) -> void:
	var old := best_race(track_id)
	if old <= 0.0 or time < old:
		_load().set_value("best_race", track_id, time)
		_load().set_value("best_race_physics", track_id, PHYSICS_VERSION)
		if TrackDefs.generated(track_id):
			_load().set_value("best_race_layout", track_id, TrackDefs.GEN_VERSION)
	if place == 1:
		_load().set_value("wins", track_id, wins(track_id) + 1)
	_load().set_value("stats", "races", races_done() + 1)
	_save()

static func add_cup_win() -> void:
	_load().set_value("stats", "cups", cups_won() + 1)
	_save()

static func races_done() -> int:
	return int(_load().get_value("stats", "races", 0))

static func cups_won() -> int:
	return int(_load().get_value("stats", "cups", 0))

static func total_wins() -> int:
	var cfg := _load()
	var n := 0
	if cfg.has_section("wins"):
		for id: String in cfg.get_section_keys("wins"):
			n += int(cfg.get_value("wins", id, 0))
	return n

## Tracks whose best lap earns medal `best_index` or better (0 AUTHOR, 1 GOLD).
static func medal_count(best_index: int) -> int:
	var cfg := _load()
	var ids := {}
	for sec: String in ["best_lap", "medal"]:
		if cfg.has_section(sec):
			for id: String in cfg.get_section_keys(sec):
				ids[id] = true
	var n := 0
	for id: String in ids:
		var m := medal(id)
		if m >= 0 and m <= best_index:
			n += 1
	return n

# --- Paint jobs ---------------------------------------------------------------------

## [have, need] towards a paint job.
static func paint_progress(i: int) -> Vector2i:
	if i < 0 or i >= PAINT_GOALS.size():
		return Vector2i(0, 1)
	var goal: Array = PAINT_GOALS[i]
	var need := int(goal[1])
	var have := 0
	match str(goal[0]):
		"races": have = races_done()
		"wins": have = total_wins()
		"gold": have = medal_count(1)
		"author": have = medal_count(0)
		"cups": have = cups_won()
	return Vector2i(mini(have, need), need)

static func paint_unlocked(i: int) -> bool:
	var p := paint_progress(i)
	return p.y == 0 or p.x >= p.y

static func paint_goal(i: int) -> String:
	if i < 0 or i >= PAINT_GOALS.size():
		return ""
	var goal: Array = PAINT_GOALS[i]
	var n := int(goal[1])
	match str(goal[0]):
		"races": return "Finish %d races" % n
		"wins": return "Win a race" if n == 1 else "Win %d races" % n
		"gold": return "Earn %d GOLD medals in Time Trial" % n
		"author": return "Beat an AUTHOR time in Time Trial"
		"cups": return "Win a 4-race cup"
	return "Unlocked from the start"

## The garage's paint if it is unlocked (or a test run asked for it), else Factory.
static func paint_to_use() -> int:
	var p := clampi(Settings.car_paint, 0, PAINT_GOALS.size() - 1)
	return p if paint_unlocked(p) or Settings.automated() else 0

static func unlocked_paints() -> Array[int]:
	var out: Array[int] = []
	for i in range(PAINT_GOALS.size()):
		if paint_unlocked(i):
			out.append(i)
	return out

## Medal times [author, gold, silver, bronze] for a track (seconds per lap).
static func medal_times(track: RaceTrack) -> PackedFloat32Array:
	var key := "%s@%d" % [track.id, PHYSICS_VERSION]
	var ref := float(_load().get_value("reference", key, 0.0))
	if ref <= 0.0:
		ref = reference_lap(track)
		_load().set_value("reference", key, ref)
		_save()
	var out := PackedFloat32Array()
	for f: float in MEDAL_FACTORS:
		out.append(snappedf(ref * f, 0.01))
	return out

## The medal a lap earns if the track's reference is already known (menus
## must not run the reference simulation), else -1. Until the current
## physics has a reference, the last older one judges the lap, so medals
## (and the paints they unlock) survive a physics update.
static func cached_medal(track_id: String, lap: float, physics := PHYSICS_VERSION) -> int:
	var ref := 0.0
	var v := physics
	while ref <= 0.0 and v >= 1:
		ref = float(_load().get_value("reference", "%s@%d" % [track_id, v], 0.0))
		v -= 1
	if ref <= 0.0 or lap <= 0.0:
		return -1
	var times := PackedFloat32Array()
	for f: float in MEDAL_FACTORS:
		times.append(snappedf(ref * f, 0.01))
	return medal_for(times, lap)

## Best medal index for a lap time (0 author .. 3 bronze), -1 for none.
static func medal_for(times: PackedFloat32Array, lap: float) -> int:
	if lap <= 0.0:
		return -1
	for i in range(times.size()):
		if lap <= times[i]:
			return i
	return -1

# --- Ghosts ---------------------------------------------------------------------------

static func _ghost_path(track_id: String) -> String:
	return GHOST_DIR + track_id.replace(":", "_") + ".ghost"

static func save_ghost(track_id: String, samples: PackedVector3Array) -> void:
	if Settings.automated():
		return
	_load().set_value("ghost_physics", track_id, PHYSICS_VERSION)
	_save()
	DirAccess.make_dir_recursive_absolute(GHOST_DIR)
	var f := FileAccess.open(_ghost_path(track_id), FileAccess.WRITE)
	if f != null:
		f.store_var(samples)

static func load_ghost(track_id: String) -> PackedVector3Array:
	# A ghost driven with other handling would be no fair pacer.
	if int(_load().get_value("ghost_physics", track_id, PHYSICS_VERSION)) != PHYSICS_VERSION:
		return PackedVector3Array()
	var path := _ghost_path(track_id)
	if not FileAccess.file_exists(path):
		return PackedVector3Array()
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return PackedVector3Array()
	var v: Variant = f.get_var()
	return v if v is PackedVector3Array else PackedVector3Array()

# --- Reference lap -------------------------------------------------------------------

## The hard bot's flying lap on `track` (seconds), with the real physics:
## a standing-start lap first, then the timed one.
static func reference_lap(track: RaceTrack) -> float:
	var sim := SimRace.new()
	sim.track = track
	var car := RaceCar.new()
	car.race = sim
	var g: Array = track.grid(0)
	car.st.pos = g[0]
	car.st.rot = g[1]
	car.tracker = RaceTrack.Tracker.new(track, float(g[2]))
	var bot := RaceBot.new(car, 2)
	bot.lane = 0.0
	bot._phase = -PI * 0.5  # form at its average
	var dt := 1.0 / 60.0
	var t := 0.0
	var lap_start := -1.0
	var result := 0.0
	var steps := 0
	while steps < 60 * 240:
		steps += 1
		var inp := bot.think(dt, sim, [])
		var before := car.tracker.crossings
		car.simulate(dt, inp, [], bot.top_mult())
		t += dt
		if car.tracker.crossings > before:
			if car.tracker.crossings == 2:
				lap_start = t
			elif car.tracker.crossings == 3:
				result = t - lap_start
				break
	car.free()
	sim.free()
	if result <= 0.0:
		result = track.length / 420.0
	return result

## Stand-in race for the offline lap (no effects, no network).
class SimRace extends Node:
	var track: RaceTrack
	func fx_boost(_c: Variant) -> void: pass
	func fx_jump(_c: Variant) -> void: pass
	func fx_slip(_c: Variant) -> void: pass
	func fx_miniturbo(_c: Variant, _l: int) -> void: pass
	func fx_drift_level(_c: Variant, _l: int) -> void: pass
	func fx_land(_c: Variant) -> void: pass
	func fx_wall(_c: Variant, _s: float) -> void: pass
	func fx_bump(_c: Variant, _o: Variant, _s: float) -> void: pass
	func reset_car(c: Variant) -> void:
		var car: RaceCar = c
		var s := car.tracker.s
		car.st.pos = track.at(s, 0.0)
		car.st.rot = track.angle_at(s)
		car.st.vel = Vector2.ZERO
		car.stuck = 0.0
