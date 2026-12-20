class_name GolfConfig
extends RefCounted
## Puttline's own settings and best rounds (user://golf.cfg), kept apart
## from the shooter's Settings. The player name, LAN port, colour, volumes
## and the generic test switches (--host, --join, --bot, --quit-after,
## --screenshot) stay in Settings.
##
## Command line (after `--`):
##   --golf                 open Puttline instead of Hardline
##   --golf-bots=<0..7>     bot golfers (automated runs default to 0)
##   --golf-skill=<0..2>    bot skill: easy, normal, hard
##   --golf-course=<id>     course (pier)
##   --golf-quick           a quick three-hole match instead of nine
##   --golf-hole=<n>        start the match on hole n (1-based; tests)
##   --golf-warmup=<sec>    warm-up length (tests)

const PATH := "user://golf.cfg"

static var bots := 3
static var skill := 1
static var course := "pier"
static var quick := false
static var start_hole := 0
static var warmup := -1.0
static var _loaded := false
static var _launch := false
static var _records := {}

static func ensure() -> void:
	if _loaded:
		return
	_loaded = true
	if not Settings.automated():
		var cfg := ConfigFile.new()
		if cfg.load(PATH) == OK:
			bots = clampi(int(cfg.get_value("golf", "bots", bots)), 0, 7)
			skill = clampi(int(cfg.get_value("golf", "skill", skill)), 0, 2)
			quick = bool(cfg.get_value("golf", "quick", quick))
			course = str(cfg.get_value("golf", "course", course))
			if cfg.has_section("records"):
				for k in cfg.get_section_keys("records"):
					_records[k] = int(cfg.get_value("records", k))
	else:
		bots = 0
	for arg in OS.get_cmdline_user_args():
		var key := arg.get_slice("=", 0)
		var value := arg.substr(key.length() + 1)
		match key:
			"--golf": _launch = true
			"--golf-bots": bots = clampi(value.to_int(), 0, 7)
			"--golf-skill": skill = clampi(value.to_int(), 0, 2)
			"--golf-course": course = value
			"--golf-quick": quick = true
			"--golf-hole": start_hole = maxi(0, value.to_int() - 1)
			"--golf-warmup": warmup = value.to_float()
	if not GolfCourses.has(course):
		course = GolfCourses.ORDER[0]

static func wants_launch() -> bool:
	ensure()
	return _launch

static func save() -> void:
	if Settings.automated():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("golf", "bots", bots)
	cfg.set_value("golf", "skill", skill)
	cfg.set_value("golf", "quick", quick)
	cfg.set_value("golf", "course", course)
	for k: String in _records:
		cfg.set_value("records", k, _records[k])
	cfg.save(PATH)

## Best total on a course (9 or quick 3) on this machine, 0 if none.
static func best(key: String) -> int:
	ensure()
	return int(_records.get(key, 0))

## Records a finished round; true when it is a new best.
static func record(key: String, total: int) -> bool:
	var old := best(key)
	if old > 0 and total >= old:
		return false
	_records[key] = total
	save()
	return true

## "E", "+3", "-2": strokes against par.
static func to_par_text(d: int) -> String:
	if d == 0:
		return "E"
	return ("+%d" % d) if d > 0 else str(d)

## The name of a hole score against its par.
static func score_name(strokes: int, par: int) -> String:
	if strokes == 1:
		return "HOLE IN ONE"
	match strokes - par:
		-3: return "ALBATROSS"
		-2: return "EAGLE"
		-1: return "BIRDIE"
		0: return "PAR"
		1: return "BOGEY"
		2: return "DOUBLE BOGEY"
	return "+%d" % (strokes - par) if strokes > par else "UNDER"
