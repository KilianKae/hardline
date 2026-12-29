class_name FrontConfig
extends RefCounted
## Frontline's own settings (user://frontline.cfg), kept apart from Hardline's
## Settings. Shared options (player name, LAN port, volumes, colour, --host,
## --join, --bot, --quit-after, --screenshot) live in Settings.
##
## Command line (after `--`):
##   --frontline             open Frontline instead of Hardline
##   --front-seats=<2|4|6|8> seats at the table (bots fill the empty ones)
##   --front-skill=<0..2>    bot skill: easy, normal, hard
##   --front-deck=<0..3>     your faction deck (0 Suns, 1 Tides, 2 Leaves, 3 Stars)
##   --front-pace=<0..2>     turn timer: relaxed 22 s, normal 14 s, fast 9 s
##   --front-warmup=<sec>    warm-up length (tests)
##   --front-speed=<x>       every timer runs this many times faster (tests)
##   --front-seed=<n>        deterministic RNG seed (tests)
##   --front-quick           play as QUICK GAME (bots from SkillLadder)
##   --front-war             the hosted table is a co-op Conquest
##   --front-allies=<0..3>   its bot heroes at the start
##   --front-grade=<0..2>    its difficulty: story, normal, heroic

const PATH := "user://frontline.cfg"
const PACE_NAMES := ["Relaxed", "Normal", "Fast"]
const PACE_SECONDS := [22.0, 14.0, 9.0]
const LADDER_ID := "frontline"

static var seats := 2
static var skill := 1
static var deck := 0
static var pace := 1
static var warmup := -1.0
static var speed := 1.0
static var seed := 0
static var quick := false
static var quick_match := false
static var matches_won := 0
static var rounds_won := 0
static var conquests_won := 0
static var run: FrontRun          # the Conquest in progress, or null
static var conquest := false      # the next table plays `run`
static var war: FrontWar          # the co-op Conquest in progress, or null
static var warband := false       # the next hosted table is a co-op Conquest
static var allies := 0
static var grade := 1
static var wars_won := 0
static var war_best := -1         # the hardest grade a war was won on
static var _loaded := false
static var _launch := false

static func bot_skill() -> int:
	return SkillLadder.quick_skill(LADDER_ID) if quick else skill

## Seats of the next table: a quick game is one duel, and grows with the players who join.
static func table_seats() -> int:
	return 2 if quick_match or conquest else FrontSim.even_seats(seats)

static func ensure() -> void:
	if _loaded:
		return
	_loaded = true
	if not Settings.automated():
		var cfg := ConfigFile.new()
		if cfg.load(PATH) == OK:
			seats = FrontSim.even_seats(int(cfg.get_value("frontline", "seats", seats)))
			skill = clampi(int(cfg.get_value("frontline", "skill", skill)), 0, 2)
			deck = clampi(int(cfg.get_value("frontline", "deck", deck)), 0, 3)
			pace = clampi(int(cfg.get_value("frontline", "pace", pace)), 0, 2)
			matches_won = int(cfg.get_value("records", "matches_won", 0))
			rounds_won = int(cfg.get_value("records", "rounds_won", 0))
			conquests_won = int(cfg.get_value("records", "conquests_won", 0))
			var saved: Variant = cfg.get_value("conquest", "run", {})
			if saved is Dictionary and not saved.is_empty():
				run = FrontRun.from_dict(saved)
			allies = clampi(int(cfg.get_value("war", "allies", allies)), 0, FrontWar.MAX_HEROES - 1)
			grade = clampi(int(cfg.get_value("war", "grade", grade)), 0, 2)
			wars_won = int(cfg.get_value("records", "wars_won", 0))
			war_best = clampi(int(cfg.get_value("records", "war_best", -1)), -1, 2)
			var campaign: Variant = cfg.get_value("war", "war", {})
			if campaign is Dictionary and not campaign.is_empty():
				war = FrontWar.from_dict(campaign)
	for arg in OS.get_cmdline_user_args():
		var key := arg.get_slice("=", 0)
		var value := arg.substr(key.length() + 1)
		match key:
			"--frontline": _launch = true
			"--front-seats": seats = FrontSim.even_seats(value.to_int())
			"--front-skill": skill = clampi(value.to_int(), 0, 2)
			"--front-deck": deck = clampi(value.to_int(), 0, 3)
			"--front-pace": pace = clampi(value.to_int(), 0, 2)
			"--front-warmup": warmup = value.to_float()
			"--front-speed": speed = clampf(value.to_float(), 0.1, 50.0)
			"--front-seed": seed = value.to_int()
			"--front-war": warband = true
			"--front-allies": allies = clampi(value.to_int(), 0, FrontWar.MAX_HEROES - 1)
			"--front-grade": grade = clampi(value.to_int(), 0, 2)
			"--front-quick":
				quick = true
				quick_match = true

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
	cfg.set_value("frontline", "seats", seats)
	cfg.set_value("frontline", "skill", skill)
	cfg.set_value("frontline", "deck", deck)
	cfg.set_value("frontline", "pace", pace)
	cfg.set_value("records", "matches_won", matches_won)
	cfg.set_value("records", "rounds_won", rounds_won)
	cfg.set_value("records", "conquests_won", conquests_won)
	if run != null and not run.over:
		cfg.set_value("conquest", "run", run.to_dict())
	cfg.set_value("war", "allies", allies)
	cfg.set_value("war", "grade", grade)
	cfg.set_value("records", "wars_won", wars_won)
	cfg.set_value("records", "war_best", war_best)
	if war != null and war.begun and not war.over:
		cfg.set_value("war", "war", war.to_dict())
	cfg.save(PATH)
