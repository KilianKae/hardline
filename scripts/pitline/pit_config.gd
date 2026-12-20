class_name PitConfig
extends RefCounted
## Pitline's own settings and best times (user://pitline.cfg), kept apart
## from the shooter's Settings so the games don't share a file section.
## The player name, LAN port, volumes and the generic test switches
## (--host, --join, --bot, --quit-after, --screenshot) stay in Settings.
##
## Command line (after `--`):
##   --pitline              open Pitline instead of Hardline
##   --pit-bots=<0..7>      AI rivals (automated runs default to 0)
##   --pit-skill=<0..2>     bot skill: easy, normal, hard
##   --pit-maze=<id>        fresh (a new generated maze every round, the
##                          default) or the first classic maze (maple_run,
##                          switchback, whirlpool; rounds then cycle them)
##   --pit-seed=<n>         the first fresh maze's seed (tests, screenshots)
##   --pit-wins=<1..9>      round wins that take the match
##   --pit-no-jolts         checkpoints do not shake the rivals' boards
##   --pit-couch=<devs>     split screen: keys_a,keys_b,pad:0,... (2-4)
##   --pit-warmup=<sec>     warm-up length (tests)
##   --pit-quick            host as QUICK PLAY does (SkillLadder bots, a
##                          report at the match's end; tests)

const PATH := "user://pitline.cfg"

static var bots := 1
static var skill := 0
## "fresh" (PitMazes.FRESH) or the classic maze to start from.
static var maze := "fresh"
static var seed := -1
static var wins := 3
static var jolts := true
static var warmup := -1.0
## This session is QUICK PLAY (the menu's PLAY hosting): bots are at least
## one and their level comes from SkillLadder, not from `skill`.
static var quick := false
## Couch race on this machine: one device per local player, P1 first.
static var couch := PackedStringArray()
static var _loaded := false
static var _launch := false
static var _records := {}
## The last launch's first fresh board on this machine: {theme, layout}, so
## the next launch opens on a different one.
static var _last_first := {}

## Loads the file once (never in automated runs) and reads the switches.
static func ensure() -> void:
	if _loaded:
		return
	_loaded = true
	if not Settings.automated():
		var cfg := ConfigFile.new()
		if cfg.load(PATH) == OK:
			bots = clampi(int(cfg.get_value("pitline", "bots", bots)), 0, 7)
			skill = clampi(int(cfg.get_value("pitline", "skill", skill)), 0, 2)
			wins = clampi(int(cfg.get_value("pitline", "wins", wins)), 1, 9)
			jolts = bool(cfg.get_value("pitline", "jolts", jolts))
			# "mazes", not round 1's "maze": a classic pick saved before
			# fresh mazes existed does not hide them.
			maze = str(cfg.get_value("pitline", "mazes", maze))
			_last_first = {"theme": str(cfg.get_value("first", "theme", "")), "layout": str(cfg.get_value("first", "layout", ""))}
			for k in cfg.get_section_keys("records") if cfg.has_section("records") else PackedStringArray():
				_records[k] = float(cfg.get_value("records", k))
	else:
		bots = 0
	for arg in OS.get_cmdline_user_args():
		var key := arg.get_slice("=", 0)
		var value := arg.substr(key.length() + 1)
		match key:
			"--pitline": _launch = true
			"--pit-bots": bots = clampi(value.to_int(), 0, 7)
			"--pit-skill": skill = clampi(value.to_int(), 0, 2)
			"--pit-maze": maze = value
			"--pit-seed": seed = maxi(1, value.to_int())
			"--pit-quick": quick = true
			"--pit-wins": wins = clampi(value.to_int(), 1, 9)
			"--pit-no-jolts": jolts = false
			"--pit-couch": couch = value.split(",", false)
			"--pit-warmup": warmup = value.to_float()
	if maze != PitMazes.FRESH and not PitMazes.DEFS.has(maze):
		maze = PitMazes.FRESH

## --pitline on the command line: true once (the main menu routes here).
## Whether --pitline was given, without using it up (see `take_launch`).
static func wants_launch() -> bool:
	ensure()
	return _launch

static func take_launch() -> bool:
	ensure()
	var l := _launch
	_launch = false
	return l

static func save() -> void:
	if Settings.automated():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("pitline", "bots", bots)
	cfg.set_value("pitline", "skill", skill)
	cfg.set_value("pitline", "wins", wins)
	cfg.set_value("pitline", "jolts", jolts)
	cfg.set_value("pitline", "mazes", maze)
	for k: String in _records:
		cfg.set_value("records", k, _records[k])
	if not _last_first.is_empty():
		cfg.set_value("first", "theme", _last_first.get("theme", ""))
		cfg.set_value("first", "layout", _last_first.get("layout", ""))
	cfg.save(PATH)

static func last_first() -> Dictionary:
	ensure()
	return _last_first

## Round 1 of a launch is about to be raced on `m` (fresh): remembered for
## the next launch (never in automated runs).
static func remember_first(m: PitMaze) -> void:
	ensure()
	if m == null or not m.fresh or Settings.automated():
		return
	_last_first = {"theme": m.theme, "layout": m.layout}
	save()

static func best(maze_id: String) -> float:
	ensure()
	return float(_records.get(maze_id, 0.0))

## Records a finish; true when it is a new best on this machine.
static func record(maze_id: String, time: float) -> bool:
	var old := best(maze_id)
	if old > 0.0 and time >= old:
		return false
	_records[maze_id] = time
	save()
	return true

static func time_text(t: float) -> String:
	if t <= 0.0:
		return "--:--.--"
	var m := int(t / 60.0)
	return "%d:%05.2f" % [m, t - m * 60.0]

## The bot level this session uses: quick play follows SkillLadder (0 easy,
## 1 normal, 2 hard, the same as PitBot's skills), a custom game its pick.
static func race_skill() -> int:
	return SkillLadder.quick_skill("pitline") if quick else skill

## Bots this session wants: quick play always races at least one.
static func race_bots() -> int:
	return maxi(1, bots) if quick else bots
