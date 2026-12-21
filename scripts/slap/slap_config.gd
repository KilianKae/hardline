class_name SlapConfig
extends RefCounted
## Slapline's own options (user://slap.cfg), apart from the shooter's
## Settings. The player name, LAN port, volumes and the generic test
## switches (--host, --join, --bot, --quit-after, --screenshot, --net-sim)
## stay in Settings.
##
## Command line (after `--`):
##   --slap                 open Slapline instead of Hardline
##   --slap-bots=<0..7>     AI players (automated runs default to 0)
##   --slap-skill=<0..3>    bot skill: easy, normal, hard, mixed
##   --slap-rules=<id>      classic, wild, ratscrew or jacks
##   --slap-minutes=<2..5>  main round length before sudden death
##   --slap-couch=<keys>    shared screen: z,m,q,p,pad:0,... (2-4)
##   --slap-lobby=<sec>     lobby length (tests)
##   --slap-seed=<n>        deal seed (tests)

const PATH := "user://slap.cfg"
const SKILLS := ["Easy", "Normal", "Hard", "Mixed"]

static var bots := 3
static var skill := 3
static var rules := "classic"
static var minutes := 3
static var lobby := -1.0
static var seed := 0
## Test: local players are driven by a "human model" (synthetic key presses
## at a bot-like reaction time after the card shows on screen), skill 0-2;
## -1 off. It also gives every bot the same mean, to measure fairness.
static var human := -1
## The next table is hosted for others (HOST LAN / STEAM): a full lobby.
static var open := false
## This table is a QUICK PLAY game: its bots use SkillLadder's level, and a
## solo game against them moves the ladder. Set by the menu, used once.
static var quick := false
## Couch game on this machine: one slap key or pad per local player, P1 first.
static var couch := PackedStringArray()
static var wins := 0
static var games := 0
static var best_ms := 0
static var _loaded := false

static func ensure() -> void:
	if _loaded:
		return
	_loaded = true
	if not Settings.automated():
		var cfg := ConfigFile.new()
		if cfg.load(PATH) == OK:
			bots = clampi(int(cfg.get_value("slap", "bots", bots)), 0, 7)
			skill = clampi(int(cfg.get_value("slap", "skill", skill)), 0, 3)
			rules = str(cfg.get_value("slap", "rules", rules))
			minutes = clampi(int(cfg.get_value("slap", "minutes", minutes)), 2, 5)
			wins = int(cfg.get_value("records", "wins", 0))
			games = int(cfg.get_value("records", "games", 0))
			best_ms = int(cfg.get_value("records", "best_ms", 0))
	else:
		bots = 0
	for arg in OS.get_cmdline_user_args():
		var key := arg.get_slice("=", 0)
		var value := arg.substr(key.length() + 1)
		match key:
			"--slap-bots": bots = clampi(value.to_int(), 0, 7)
			"--slap-skill": skill = clampi(value.to_int(), 0, 3)
			"--slap-rules": rules = value
			"--slap-minutes": minutes = clampi(value.to_int(), 1, 5)
			"--slap-couch": couch = value.split(",", false)
			"--slap-lobby": lobby = value.to_float()
			"--slap-seed": seed = value.to_int()
			"--slap-human": human = clampi(value.to_int(), 0, 2)
	if not SlapRules.SETS.has(rules):
		rules = "classic"

static func save() -> void:
	if Settings.automated():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("slap", "bots", bots)
	cfg.set_value("slap", "skill", skill)
	cfg.set_value("slap", "rules", rules)
	cfg.set_value("slap", "minutes", minutes)
	cfg.set_value("records", "wins", wins)
	cfg.set_value("records", "games", games)
	cfg.set_value("records", "best_ms", best_ms)
	cfg.save(PATH)

## A finished game on this machine (records on the menu).
static func record(won: bool, react_ms: int) -> void:
	ensure()
	if Settings.automated():
		return
	games += 1
	if won:
		wins += 1
	if react_ms > 0 and (best_ms <= 0 or react_ms < best_ms):
		best_ms = react_ms
	save()
