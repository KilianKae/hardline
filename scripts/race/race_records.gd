class_name RaceRecords
extends RefCounted
## Personal bests, medals and best-lap ghosts per track (this machine only).
##
## Medal times come from the track itself: the hard bot's flying lap,
## simulated offline with the real car physics (`reference_lap`), is the
## AUTHOR time; GOLD, SILVER and BRONZE are 4 %, 13 % and 30 % slower. The
## reference is cached per track and physics version. Ghosts are the best
## lap's samples (20 per second) saved as bytes in user://race_ghosts/.
## Automated test runs never write anything.

const PATH := "user://race_records.cfg"
const GHOST_DIR := "user://race_ghosts/"
## Bump when the car physics change (old reference laps go stale).
const PHYSICS_VERSION := 1
const MEDALS := ["AUTHOR", "GOLD", "SILVER", "BRONZE"]
const MEDAL_FACTORS := [1.0, 1.04, 1.13, 1.30]
const MEDAL_COLORS := [Color("#3ae0d8"), Color("#ffc93a"), Color("#d7dde8"), Color("#d08a4e")]
const GHOST_RATE := 20.0

static var _cfg: ConfigFile

static func _load() -> ConfigFile:
	if _cfg == null:
		_cfg = ConfigFile.new()
		_cfg.load(PATH)
	return _cfg

static func _save() -> void:
	if Settings.automated():
		return
	_load().save(PATH)

static func best_lap(track_id: String) -> float:
	return float(_load().get_value("best_lap", track_id, 0.0))

static func best_race(track_id: String) -> float:
	return float(_load().get_value("best_race", track_id, 0.0))

static func wins(track_id: String) -> int:
	return int(_load().get_value("wins", track_id, 0))

## Records a lap; true when it is a new personal best.
static func submit_lap(track_id: String, time: float) -> bool:
	var old := best_lap(track_id)
	if old > 0.0 and time >= old:
		return false
	_load().set_value("best_lap", track_id, time)
	_save()
	return true

static func submit_race(track_id: String, time: float, place: int) -> void:
	var old := best_race(track_id)
	if old <= 0.0 or time < old:
		_load().set_value("best_race", track_id, time)
	if place == 1:
		_load().set_value("wins", track_id, wins(track_id) + 1)
	_save()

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
## must not run the reference simulation), else -1.
static func cached_medal(track_id: String, lap: float) -> int:
	var ref := float(_load().get_value("reference", "%s@%d" % [track_id, PHYSICS_VERSION], 0.0))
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
	DirAccess.make_dir_recursive_absolute(GHOST_DIR)
	var f := FileAccess.open(_ghost_path(track_id), FileAccess.WRITE)
	if f != null:
		f.store_var(samples)

static func load_ghost(track_id: String) -> PackedVector3Array:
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
