class_name PresConfig
extends RefCounted
## Crownline's own settings (user://president.cfg), kept apart from the
## shooter's Settings. The player name, LAN port, volumes, colour and the
## generic test switches (--host, --join, --bot, --quit-after,
## --screenshot) stay in Settings.
##
## Command line (after `--`):
##   --president             open Crownline instead of Hardline
##   --pres-seats=<3..8>     seats at the table (bots fill the empty ones)
##   --pres-skill=<0..2>     bot skill: easy, normal, hard
##   --pres-rounds=<1..9>    rounds in a match
##   --pres-pace=<0..2>      turn timer: relaxed 25 s, normal 15 s, fast 8 s
##   --pres-warmup=<sec>     warm-up length (tests)
##   --pres-speed=<x>        every timer runs this many times faster (tests)
##   --pres-seed=<n>         the first deal's seed (tests)
##   --pres-classic          no dethroning (a beaten President keeps playing)
##   --pres-twos-clear       playing a 2 clears the pile immediately
##   --pres-revolution       4-of-a-kind reverses rank order for the round
##   --pres-quick            play as a QUICK GAME (bots from the SkillLadder)
##   --pres-fast-finish=<x>  bots-only speed-up once every human is out (tests)

const PATH := "user://president.cfg"
const PACE_NAMES := ["Relaxed", "Normal", "Fast"]
const PACE_SECONDS := [25.0, 15.0, 8.0]

static var seats := 5
static var skill := 1
static var rounds := 5
## A QUICK GAME (solo or a party) plays this many rounds, whatever the CUSTOM
## GAME stepper says: 5 rounds ran 7-8 minutes, 3 run about 4.
const QUICK_ROUNDS := 3
## Set when this match came from QUICK GAME (party included); `quick` is the
## narrower "solo quick play against bots" that feeds the SkillLadder.
static var quick_match := false
## --pres-rounds was given: it wins over QUICK_ROUNDS (tests).
static var rounds_forced := false
static var pace := 1
static var warmup := -1.0
static var speed := 1.0
static var seed := 0
## A President who doesn't go out first is dethroned (drops to Scum).
static var dethrone := true
## Optional house rules (CUSTOM GAME).
static var twos_clear := false
static var revolution := false
## This table came from QUICK GAME (not custom, not a party): bots follow
## the SkillLadder, and a solo match's result moves it.
static var quick := false
## Once every human is out, the bots play the round out this many times
## faster (tune here; 1 turns it off). Default 2.5.
static var fast_finish := 2.5
const LADDER_ID := "president"

## The bots' skill for a new match: the ladder's in quick play, else the
## player's pick.
static func bot_skill() -> int:
	return SkillLadder.quick_skill(LADDER_ID) if quick else skill
static var matches_won := 0
static var presidencies := 0
static var _loaded := false
static var _launch := false

static func ensure() -> void:
	if _loaded:
		return
	_loaded = true
	if not Settings.automated():
		var cfg := ConfigFile.new()
		if cfg.load(PATH) == OK:
			seats = clampi(int(cfg.get_value("president", "seats", seats)), 3, 8)
			skill = clampi(int(cfg.get_value("president", "skill", skill)), 0, 2)
			rounds = clampi(int(cfg.get_value("president", "rounds", rounds)), 1, 9)
			pace = clampi(int(cfg.get_value("president", "pace", pace)), 0, 2)
			dethrone = bool(cfg.get_value("president", "dethrone", dethrone))
			twos_clear = bool(cfg.get_value("president", "twos_clear", twos_clear))
			revolution = bool(cfg.get_value("president", "revolution", revolution))
			matches_won = int(cfg.get_value("records", "matches_won", 0))
			presidencies = int(cfg.get_value("records", "presidencies", 0))
	for arg in OS.get_cmdline_user_args():
		var key := arg.get_slice("=", 0)
		var value := arg.substr(key.length() + 1)
		match key:
			"--president": _launch = true
			"--pres-seats": seats = clampi(value.to_int(), 3, 8)
			"--pres-skill": skill = clampi(value.to_int(), 0, 2)
			"--pres-rounds":
				rounds = clampi(value.to_int(), 1, 9)
				rounds_forced = true
			"--pres-pace": pace = clampi(value.to_int(), 0, 2)
			"--pres-warmup": warmup = value.to_float()
			"--pres-speed": speed = clampf(value.to_float(), 0.1, 50.0)
			"--pres-seed": seed = value.to_int()
			"--pres-classic": dethrone = false
			"--pres-twos-clear": twos_clear = true
			"--pres-revolution": revolution = true
			"--pres-quick":
				quick = true
				quick_match = true
			"--pres-fast-finish": fast_finish = clampf(value.to_float(), 1.0, 10.0)

static func turn_seconds() -> float:
	ensure()
	return PACE_SECONDS[pace]

static func wants_launch() -> bool:
	ensure()
	return _launch

static func save() -> void:
	if Settings.automated():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("president", "seats", seats)
	cfg.set_value("president", "dethrone", dethrone)
	cfg.set_value("president", "twos_clear", twos_clear)
	cfg.set_value("president", "revolution", revolution)
	cfg.set_value("president", "skill", skill)
	cfg.set_value("president", "rounds", rounds)
	cfg.set_value("president", "pace", pace)
	cfg.set_value("records", "matches_won", matches_won)
	cfg.set_value("records", "presidencies", presidencies)
	cfg.save(PATH)
