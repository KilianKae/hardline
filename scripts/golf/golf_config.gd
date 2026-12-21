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
##   --golf-course=<id>     gen (a new course every match, the default) or pier (classic)
##   --golf-human=casual|good   play through input events like a person (playtests; see GolfHands)
##   --golf-hands=keys|mouse    which hands the human model uses
##   --golf-seed=<n>        the first generated course's seed (tests; later matches roll their own)
##   --golf-quick           a quick three-hole match instead of nine
##   --golf-pure            no ball-to-ball collisions (Pure Golf)
##   --golf-hole=<n>        start the match on hole n (1-based; tests)
##   --golf-warmup=<sec>    warm-up length (tests)

const PATH := "user://golf.cfg"

static var bots := 3
static var skill := 1
static var course := "gen"
static var seed := 0
static var human := ""
static var hands := "keys"
static var quick := false
## Pure Golf: balls pass through each other (no ball-to-ball collisions).
static var pure_golf := false
## Couch: this screen's players' devices, P1 first (keys_a, then keys_b,
## keys_c or pad:<n>). Set by the menu's COUCH page or --couch; the game
## clears it on leaving, so a party launch never inherits one.
static var couch := PackedStringArray()
## This machine hosts a QUICK GAME: bots take their level from SkillLadder
## (easy for a newcomer, a step up after a win), not from `skill`. Set by the
## menu's quick play (or --golf-quick-play); the game clears it on leaving.
static var quick_play := false
## A new course whose first hole the menu lays out while you read it, so a
## QUICK GAME starts on hole 1 at once (see warm_up_course).
static var warm_plan: GolfPlan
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
			pure_golf = bool(cfg.get_value("golf", "pure_golf", pure_golf))
			course = str(cfg.get_value("golf", "course_pick", course))  # round 1 saved "course" (always pier)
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
			"--golf-seed": seed = maxi(0, value.to_int())
			"--golf-human": human = value if value != "" else "casual"
			"--golf-hands": hands = value
			"--golf-quick": quick = true
			"--golf-pure": pure_golf = true
			"--golf-hole": start_hole = maxi(0, value.to_int() - 1)
			"--golf-warmup": warmup = value.to_float()
			"--couch": couch = value.split(",", false)
			"--golf-quick-play": quick_play = true
	if course != "gen" and not GolfCourses.has(course):
		course = "gen"

## How much closer than the whole frame the view may zoom on a small hole
## (1.0: never; a hand-tunable feel constant).
const ZOOM_CAP := 1.12

## The courses the menu offers: [id, label].
## Starts laying out the first hole of the next generated course in the
## background (menu open). Cheap: one hole, then the plan rests.
static func warm_up_course() -> void:
	if course != "gen" or seed > 0 or start_hole > 0:
		return
	if warm_plan != null and warm_plan.quick == quick:
		return
	drop_warm_course()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	warm_plan = GolfPlan.generated((rng.randi() & 0x3fffffff) + 1, quick)
	warm_plan.just_first = true
	warm_plan.start()

## The warmed-up course for a host starting now (null if none fits).
static func take_warm_course() -> GolfPlan:
	var p := warm_plan
	warm_plan = null
	if p == null or course != "gen" or seed > 0 or start_hole > 0 or p.quick != quick:
		if p != null:
			p.stop()
		return null
	p.just_first = false
	return p

static func drop_warm_course() -> void:
	if warm_plan != null:
		warm_plan.stop()
		warm_plan = null

## The bots' level for the game this machine hosts.
static func bot_skill() -> int:
	return SkillLadder.quick_skill("golf") if quick_play else clampi(skill, 0, 2)

static func course_choices() -> Array:
	var out: Array = [["gen", "New every match"]]
	for cid: String in GolfCourses.ORDER:
		out.append([cid, "Classic: " + str(GolfCourses.course(cid).name)])
	return out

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
	cfg.set_value("golf", "pure_golf", pure_golf)
	cfg.set_value("golf", "course_pick", course)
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
