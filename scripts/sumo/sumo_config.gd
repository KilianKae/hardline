class_name SumoConfig
extends RefCounted
## Edgeline's own settings and command-line switches, kept apart from the
## shared Settings autoload (user://sumo.cfg). The player's name, colour,
## port, volumes, bot skill and couch devices still come from Settings; the
## marble pattern is Dropline's list (the marbles are Dropline's).
##
## Command line (after `--`, with Settings' --host/--join/--bot/--port/...):
##   --sumo                      open Edgeline (Games registry flag)
##   --sumo-wins=<3|5|7>         round wins that take the match
##   --sumo-bots=<-1..7>         host: bots (-1 fills every empty seat)
##   --sumo-arena=<id>           the first arena (stone, garden, frost, lotus, turntable)
##   --sumo-pattern=<0..3>       marble pattern for this run
##   --sumo-warmup=<sec>         host: warm-up length (tests)

const PATH := "user://sumo.cfg"
const WINS := [3, 5, 7]
const FILL := -1

static var wins := 5
static var bots := FILL
static var first_arena := ""
static var pattern := 0
static var warmup := -1.0
static var _loaded := false
static var _args_bots := false

static func ensure() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if not Settings.automated() and cfg.load(PATH) == OK:
		wins = _wins(int(cfg.get_value("match", "wins", wins)))
		bots = clampi(int(cfg.get_value("match", "bots", bots)), -1, 7)
		pattern = clampi(int(cfg.get_value("look", "pattern", pattern)), 0, MarbleConfig.PATTERNS.size() - 1)
	for arg in OS.get_cmdline_user_args():
		var eq := arg.find("=")
		var key := arg if eq < 0 else arg.substr(0, eq)
		var value := "" if eq < 0 else arg.substr(eq + 1)
		match key:
			"--sumo-wins": wins = _wins(value.to_int())
			"--sumo-bots":
				bots = clampi(value.to_int(), -1, 7)
				_args_bots = true
			"--sumo-arena": first_arena = value
			"--sumo-pattern": pattern = clampi(value.to_int(), 0, MarbleConfig.PATTERNS.size() - 1)
			"--sumo-warmup": warmup = maxf(0.5, value.to_float())
	# Tests are reproducible: no bots unless asked for.
	if Settings.automated() and not _args_bots:
		bots = 0

static func _wins(n: int) -> int:
	return n if n in WINS else 5

static func save() -> void:
	if Settings.automated():
		return
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value("match", "wins", wins)
	cfg.set_value("match", "bots", bots)
	cfg.set_value("look", "pattern", pattern)
	cfg.save(PATH)

static func bots_text(n: int) -> String:
	if n == FILL:
		return "Fill the ring"
	return "None" if n == 0 else str(n)

# --- Records (this machine only; automated runs never write) -----------------------

const RECORDS := "user://sumo_records.cfg"
static var _rec: ConfigFile

static func _records() -> ConfigFile:
	if _rec == null:
		_rec = ConfigFile.new()
		_rec.load(RECORDS)
	return _rec

static func stat(key: String) -> int:
	return int(_records().get_value("stats", key, 0))

static func add_stat(key: String, n := 1) -> void:
	_records().set_value("stats", key, stat(key) + n)
	if not Settings.automated():
		_records().save(RECORDS)
