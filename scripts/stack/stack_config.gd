class_name StackConfig
extends RefCounted
## Teeterline's own settings (user://stack.cfg), apart from the shooter's
## Settings. The player name, LAN port, volumes and the generic test
## switches (--host, --join, --bot, --quit-after, --screenshot) stay there.
## `--stack` itself (open Teeterline) is the registry's flag (Games.LIST).
##
## Command line (after `--`):
##   --stack-bots=<0..7>     AI rivals (automated runs default to 0)
##   --stack-skill=<0..2>    bot skill: easy, normal, hard
##   --stack-mode=<m>        race, survival or mixed (alternating rounds)
##   --stack-wins=<1..9>     round wins that take the match
##   --stack-no-hexes        no curses
##   --stack-couch=<devs>    split screen: keys_a,keys_b,pad:0,... (2-4)
##   --stack-warmup=<sec>    warm-up length (tests)
##   --stack-seed=<n>        the first round's deal (tests)

const PATH := "user://stack.cfg"
const MODES := ["mixed", "race", "survival"]
const MODE_NAMES := {"mixed": "Mixed", "race": "Race", "survival": "Survival"}

static var bots := 3
static var skill := 1
static var mode := "mixed"
static var wins := 3
static var hexes := true
static var warmup := -1.0
static var seed_value := 0
static var couch := PackedStringArray()
## This session came from QUICK PLAY: bots follow the SkillLadder, and a
## quick match against bots reports to it. Not saved.
static var quick := false
static var _loaded := false
static var best_height := 0.0
static var match_wins := 0

static func ensure() -> void:
	if _loaded:
		return
	_loaded = true
	if not Settings.automated():
		var cfg := ConfigFile.new()
		if cfg.load(PATH) == OK:
			bots = clampi(int(cfg.get_value("stack", "bots", bots)), 0, 7)
			skill = clampi(int(cfg.get_value("stack", "skill", skill)), 0, 2)
			wins = clampi(int(cfg.get_value("stack", "wins", wins)), 1, 9)
			hexes = bool(cfg.get_value("stack", "hexes", hexes))
			mode = str(cfg.get_value("stack", "mode", mode))
			best_height = float(cfg.get_value("records", "best_height", 0.0))
			match_wins = int(cfg.get_value("records", "match_wins", 0))
	else:
		bots = 0
	for arg in OS.get_cmdline_user_args():
		var key := arg.get_slice("=", 0)
		var value := arg.substr(key.length() + 1)
		match key:
			"--stack-bots": bots = clampi(value.to_int(), 0, 7)
			"--stack-skill": skill = clampi(value.to_int(), 0, 2)
			"--stack-mode": mode = value
			"--stack-wins": wins = clampi(value.to_int(), 1, 9)
			"--stack-no-hexes": hexes = false
			"--stack-couch": couch = value.split(",", false)
			"--stack-warmup": warmup = value.to_float()
			"--stack-seed": seed_value = value.to_int()
	if not MODES.has(mode):
		mode = "mixed"

static func save() -> void:
	if Settings.automated():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("stack", "bots", bots)
	cfg.set_value("stack", "skill", skill)
	cfg.set_value("stack", "wins", wins)
	cfg.set_value("stack", "hexes", hexes)
	cfg.set_value("stack", "mode", mode)
	cfg.set_value("records", "best_height", best_height)
	cfg.set_value("records", "match_wins", match_wins)
	cfg.save(PATH)

## The round's mode under a match setting: mixed alternates, race first.
static func round_mode(setting: String, round_no: int) -> String:
	if setting == "mixed":
		return "race" if round_no % 2 == 1 else "survival"
	return setting

static func record_height(h: float) -> bool:
	ensure()
	if h <= best_height:
		return false
	best_height = h
	save()
	return true

## The bot skill for this session: the ladder's level for quick play, else
## the one picked in CUSTOM GAME.
static func bot_skill() -> int:
	return SkillLadder.quick_skill("stack") if quick else skill

## Bots for this session. Quick play never runs empty (a match against no one
## would tell the ladder nothing): with 0 picked it brings 3.
static func bot_count() -> int:
	return (bots if bots > 0 else 3) if quick else bots
