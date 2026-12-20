class_name MarbleConfig
extends RefCounted
## Dropline's own settings and command-line switches, kept apart from the
## shared Settings autoload (its own section of user://dropline.cfg). The
## player's name, port, volumes, bot skill and couch devices still come
## from Settings.
##
## Command line (after `--`, with Settings' --host/--join/--bot/--port/...):
##   --marble                 open Dropline instead of Hardline
##   --marble-courses=<3|4>   courses per match
##   --marble-bots=<-1..7>    host: bots (-1 fills every empty seat)
##   --course=<id>            the first course (meadow, copper, glacier, dusk:
##                            a classic match; or a generated id like g1.48213)
##   --marble-tracks=<fresh|classic>  fresh generated courses (default) or the
##                            four hand-made ones
##   --marble-seed=<n>        host: the match's first generated seed (tests)
##   --pattern=<0..3>         marble pattern for this run
##   --warmup=<sec>           host: warm-up length (tests)

const PATH := "user://dropline.cfg"
const PATTERNS := ["Swirl", "Stripes", "Spots", "Glass"]
const FILL := -1

static var courses := 4
## Fresh generated courses every race (true) or the classic four.
static var fresh := true
static var seed := -1
static var _args_tracks := false
static var bots := FILL
static var first_course := ""
static var pattern := 0
static var warmup := -1.0
static var launch := false
static var _loaded := false
static var _args_bots := false

static func ensure() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if not Settings.automated() and cfg.load(PATH) == OK:
		courses = clampi(int(cfg.get_value("match", "courses", courses)), 3, 4)
		fresh = bool(cfg.get_value("match", "fresh", fresh))
		bots = clampi(int(cfg.get_value("match", "bots", bots)), -1, 7)
		pattern = clampi(int(cfg.get_value("look", "pattern", pattern)), 0, PATTERNS.size() - 1)
	for arg in OS.get_cmdline_user_args():
		var eq := arg.find("=")
		var key := arg if eq < 0 else arg.substr(0, eq)
		var value := "" if eq < 0 else arg.substr(eq + 1)
		match key:
			"--marble": launch = true
			"--marble-courses": courses = clampi(value.to_int(), 3, 4)
			"--marble-bots":
				bots = clampi(value.to_int(), -1, 7)
				_args_bots = true
			"--course": first_course = value
			"--marble-tracks":
				fresh = value != "classic"
				_args_tracks = true
			"--marble-seed": seed = maxi(0, value.to_int())
			"--pattern": pattern = clampi(value.to_int(), 0, PATTERNS.size() - 1)
			"--warmup": warmup = maxf(0.5, value.to_float())
	# A classic course asked for by name: a classic match, unless told otherwise.
	if CourseDefs.is_classic(first_course) and not _args_tracks:
		fresh = false
	# Tests are reproducible: no bots unless asked for. A screenshot of the
	# menus alone keeps what a player sees (every empty seat filled).
	var menu_look := Settings.screenshot_path != "" and not Settings.auto_host and Settings.auto_join == "" and not Settings.bot
	if Settings.automated() and not _args_bots and not menu_look:
		bots = 0

static func save() -> void:
	if Settings.automated():
		return
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value("match", "courses", courses)
	cfg.set_value("match", "fresh", fresh)
	cfg.set_value("match", "bots", bots)
	cfg.set_value("look", "pattern", pattern)
	cfg.save(PATH)

## --marble on the command line (once: the menu clears it).
## Whether --marble was given, without using it up (see `take_launch`).
static func wants_launch() -> bool:
	ensure()
	return launch

static func take_launch() -> bool:
	ensure()
	var was := launch
	launch = false
	return was

static func bots_text(n: int) -> String:
	if n == FILL:
		return "Fill the field"
	return "None (race alone)" if n == 0 else str(n)

# --- Records (this machine only; automated runs never write) -----------------------

const RECORDS := "user://dropline_records.cfg"
static var _rec: ConfigFile

static func _records() -> ConfigFile:
	if _rec == null:
		_rec = ConfigFile.new()
		_rec.load(RECORDS)
	return _rec

static func best_time(course_id: String) -> float:
	return float(_records().get_value("best", course_id, 0.0))

## A finish time: true when it is a new personal best.
static func submit_time(course_id: String, time: float) -> bool:
	var old := best_time(course_id)
	if old > 0.0 and time >= old:
		return false
	_records().set_value("best", course_id, time)
	_save_records()
	return true

static func add_match_win() -> void:
	_records().set_value("stats", "match_wins", match_wins() + 1)
	_save_records()

static func match_wins() -> int:
	return int(_records().get_value("stats", "match_wins", 0))

static func _save_records() -> void:
	if not Settings.automated():
		_records().save(RECORDS)
