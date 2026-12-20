class_name SwerveConfig
extends RefCounted
## Swerveline's own settings and switches (user://swerve.cfg), apart from
## the shared Settings (name, colour, port, volumes, couch devices).
##
## Command line (after `--`, with Settings' --host/--join/--bot/--port/...):
##   --swerve                  open Swerveline (Games registry flag)
##   --swerve-bots=<0..7>      host: bots (automated runs have none unless asked)
##   --swerve-skill=<0..2>     host: bot skill (easy, normal, hard)
##   --swerve-target=<1..30>   points per rival that win the match (menus offer 5, 10, 15)
##   --swerve-seed=<n>         host: the first arena's seed (the next ones follow on)
##   --swerve-warmup=<sec>     host: warm-up length (tests)
##   --swerve-no-orbs          no orbs (tests)
##   --swerve-quick            host as QUICK GAME does (SkillLadder's bots, short match)
##   --swerve-human=<profile>[:keys|pad]  a human model plays the local player through
##                             real key or pad events (novice, casual, expert)
##   --swerve-shots=<prefix>   save a frame at the first crash, the duel, the replay and the podium

const PATH := "user://swerve.cfg"
const LADDER_ID := "swerve"
const TARGETS := [5, 10, 15]
## QUICK GAME per SkillLadder level: [bot skill, bots].
const QUICK_LADDER := [[0, 3], [1, 3], [2, 3]]
const QUICK_TARGET := 5

static var bots := 3
static var skill := 1
static var target := 10
static var first_seed := -1
static var warmup := -1.0
static var orbs := true
static var quick := false
static var human := ""
static var shots := ""
static var _loaded := false
static var _args_bots := false

## Time to first fun (ms): the menu's QUICK GAME press. 0: none yet.
static var play_ms := 0
static var _timed := {}

static func mark(what: String) -> void:
	if play_ms <= 0 or _timed.has(what):
		return
	_timed[what] = true
	print("[swerve-time] %s %.2f s after PLAY" % [what, (Time.get_ticks_msec() - play_ms) / 1000.0])

static func is_quick() -> bool:
	return quick and not Party.active()

## Points per rival a match is played to.
static func per_rival() -> int:
	return QUICK_TARGET if is_quick() else target

## The match target for n heads: the points per rival times the rivals,
## counting rivals past the third at half (a big field hands out far more
## points a round, and its rounds run longer).
static func target_for(n: int) -> int:
	var rivals := maxi(1, n - 1)
	var counted := float(mini(rivals, 3)) + maxf(0.0, rivals - 3) * 0.5
	return int(ceil(per_rival() * counted))

static func bot_skill() -> int:
	return int(QUICK_LADDER[SkillLadder.quick_skill(LADDER_ID)][0]) if is_quick() else skill

static func bot_count() -> int:
	return int(QUICK_LADDER[SkillLadder.quick_skill(LADDER_ID)][1]) if is_quick() else bots

static func ensure() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if not Settings.automated() and cfg.load(PATH) == OK:
		bots = clampi(int(cfg.get_value("match", "bots", bots)), 0, 7)
		skill = clampi(int(cfg.get_value("match", "skill", skill)), 0, 2)
		var t := int(cfg.get_value("match", "target", target))
		target = t if t in TARGETS else 10
	for arg in OS.get_cmdline_user_args():
		var eq := arg.find("=")
		var key := arg if eq < 0 else arg.substr(0, eq)
		var value := "" if eq < 0 else arg.substr(eq + 1)
		match key:
			"--swerve-bots":
				bots = clampi(value.to_int(), 0, 7)
				_args_bots = true
			"--swerve-skill": skill = clampi(value.to_int(), 0, 2)
			"--swerve-target": target = clampi(value.to_int(), 1, 30) if value.is_valid_int() else 10
			"--swerve-seed": first_seed = maxi(0, value.to_int())
			"--swerve-warmup": warmup = maxf(0.2, value.to_float())
			"--swerve-no-orbs": orbs = false
			"--swerve-quick": quick = true
			"--swerve-human": human = value if value != "" else "casual:keys"
			"--swerve-shots": shots = value
	if Settings.automated() and not _args_bots:
		bots = 0

static func save() -> void:
	if Settings.automated():
		return
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value("match", "bots", bots)
	cfg.set_value("match", "skill", skill)
	cfg.set_value("match", "target", target)
	cfg.save(PATH)

static func bots_text(n: int) -> String:
	return "No bots" if n <= 0 else ("1 bot" if n == 1 else "%d bots" % n)

# --- Records (this machine only; automated runs never write) ------------------------

const RECORDS := "user://swerve_records.cfg"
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
