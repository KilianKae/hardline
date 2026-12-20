class_name PullConfig
extends RefCounted
## Timberline's own settings (user://pull.cfg), apart from the shooter's
## Settings. The player name, LAN port, volumes and the generic test
## switches (--host, --join, --bot, --quit-after, --screenshot) stay there.
##
## Command line (after `--`):
##   --pull                 open Timberline instead of Hardline (Games.LIST flag)
##   --pull-bots=<0..7>     bots (automated runs default to 0)
##   --pull-skill=<0..2>    bot skill: easy, normal, hard
##   --pull-rounds=<1..9>   rounds a match
##   --pull-layers=<8..18>  tower height
##   --pull-turn=<sec>      first turn's time limit (it shrinks each turn)
##   --pull-hotseat=<1..4>  players taking turns on this machine
##   --pull-warmup=<sec>    lobby length (tests)
##   --pull-seed=<n>        the first round's tower (tests)

const PATH := "user://pull.cfg"
const TURN_TIMES := [35.0, 45.0, 60.0]

static var bots := 3
static var skill := 1
static var rounds := 3
static var layers := 15
static var turn_time := 35.0
static var hotseat := 1
static var warmup := -1.0
static var seed := -1
## This session is a QUICK PLAY game: bots play at the SkillLadder's level
## (not the custom game's), and a solo match against bots reports to it.
static var quick := false
static var quick_level := 1

## Bots in a quick game (custom games keep their own count).
const QUICK_BOTS := 3

## Rounds in a quick game: a short match (custom games keep their own).
const QUICK_ROUNDS := 2

static func round_count() -> int:
	return QUICK_ROUNDS if quick else rounds

## How many bots this session fills in.
static func bot_count() -> int:
	return QUICK_BOTS if quick else bots

## The bots' skill for this session.
static func bot_skill() -> int:
	return quick_level if quick else skill
static var _loaded := false

static func ensure() -> void:
	if _loaded:
		return
	_loaded = true
	if not Settings.automated():
		var cfg := ConfigFile.new()
		if cfg.load(PATH) == OK:
			bots = clampi(int(cfg.get_value("pull", "bots", bots)), 0, 7)
			skill = clampi(int(cfg.get_value("pull", "skill", skill)), 0, 2)
			rounds = clampi(int(cfg.get_value("pull", "rounds", rounds)), 1, 9)
			layers = clampi(int(cfg.get_value("pull", "layers", layers)), 8, 18)
			turn_time = clampf(float(cfg.get_value("pull", "turn_time", turn_time)), 15.0, 90.0)
			hotseat = clampi(int(cfg.get_value("pull", "hotseat", hotseat)), 1, 4)
	else:
		bots = 0
	for arg in OS.get_cmdline_user_args():
		var key := arg.get_slice("=", 0)
		var value := arg.substr(key.length() + 1)
		match key:
			"--pull-bots": bots = clampi(value.to_int(), 0, 7)
			"--pull-skill": skill = clampi(value.to_int(), 0, 2)
			"--pull-rounds": rounds = clampi(value.to_int(), 1, 9)
			"--pull-layers": layers = clampi(value.to_int(), 8, 18)
			"--pull-turn": turn_time = clampf(value.to_float(), 5.0, 120.0)
			"--pull-hotseat": hotseat = clampi(value.to_int(), 1, 4)
			"--pull-warmup": warmup = value.to_float()
			"--pull-seed": seed = value.to_int()

static func save() -> void:
	if Settings.automated():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("pull", "bots", bots)
	cfg.set_value("pull", "skill", skill)
	cfg.set_value("pull", "rounds", rounds)
	cfg.set_value("pull", "layers", layers)
	cfg.set_value("pull", "turn_time", turn_time)
	cfg.set_value("pull", "hotseat", hotseat)
	cfg.save(PATH)
