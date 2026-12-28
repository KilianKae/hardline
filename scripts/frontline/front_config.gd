class_name FrontConfig
extends RefCounted
## Frontline's own settings (user://frontline.cfg), kept apart from Hardline's
## Settings. Shared options (player name, LAN port, volumes, colour, --host,
## --join, --bot, --quit-after, --screenshot) live in Settings.
##
## Command line (after `--`):
##   --frontline             open Frontline instead of Hardline
##   --front-seats=<2..8>    seats at the table (bots fill the empty ones)
##   --front-skill=<0..2>    bot skill: easy, normal, hard
##   --front-deck=<0..3>     your faction deck (0 Suns, 1 Tides, 2 Leaves, 3 Stars)
##   --front-mode=<0..2>     0 Auto (Duel at 2p, Brawl at 3-8p), 1 Duel, 2 Brawl
##   --front-pace=<0..2>     turn timer: relaxed 22 s, normal 14 s, fast 9 s
##   --front-warmup=<sec>    warm-up length (tests)
##   --front-speed=<x>       every timer runs this many times faster (tests)
##   --front-seed=<n>        deterministic RNG seed (tests)
##   --front-quick           play as QUICK GAME (bots from SkillLadder)

const PATH := "user://frontline.cfg"
const PACE_NAMES := ["Relaxed", "Normal", "Fast"]
const PACE_SECONDS := [22.0, 14.0, 9.0]
const MODE_NAMES := ["Auto", "Duel (Turns)", "Brawl (Simultaneous)"]
const LADDER_ID := "frontline"

static var seats := 2
static var skill := 1
static var deck := 0
static var mode := 0
static var pace := 1
static var warmup := -1.0
static var speed := 1.0
static var seed := 0
static var quick := false
static var quick_match := false
static var matches_won := 0
static var rounds_won := 0
static var _loaded := false
static var _launch := false

static func bot_skill() -> int:
	return SkillLadder.quick_skill(LADDER_ID) if quick else skill

static func use_simultaneous(seat_count: int) -> bool:
	if mode == 1:
		return false
	if mode == 2:
		return true
	return seat_count > 2

static func ensure() -> void:
	if _loaded:
		return
	_loaded = true
	if not Settings.automated():
		var cfg := ConfigFile.new()
		if cfg.load(PATH) == OK:
			seats = clampi(int(cfg.get_value("frontline", "seats", seats)), 2, 8)
			skill = clampi(int(cfg.get_value("frontline", "skill", skill)), 0, 2)
			deck = clampi(int(cfg.get_value("frontline", "deck", deck)), 0, 3)
			mode = clampi(int(cfg.get_value("frontline", "mode", mode)), 0, 2)
			pace = clampi(int(cfg.get_value("frontline", "pace", pace)), 0, 2)
			matches_won = int(cfg.get_value("records", "matches_won", 0))
			rounds_won = int(cfg.get_value("records", "rounds_won", 0))
	for arg in OS.get_cmdline_user_args():
		var key := arg.get_slice("=", 0)
		var value := arg.substr(key.length() + 1)
		match key:
			"--frontline": _launch = true
			"--front-seats": seats = clampi(value.to_int(), 2, 8)
			"--front-skill": skill = clampi(value.to_int(), 0, 2)
			"--front-deck": deck = clampi(value.to_int(), 0, 3)
			"--front-mode": mode = clampi(value.to_int(), 0, 2)
			"--front-pace": pace = clampi(value.to_int(), 0, 2)
			"--front-warmup": warmup = value.to_float()
			"--front-speed": speed = clampf(value.to_float(), 0.1, 50.0)
			"--front-seed": seed = value.to_int()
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
	cfg.set_value("frontline", "mode", mode)
	cfg.set_value("frontline", "pace", pace)
	cfg.set_value("records", "matches_won", matches_won)
	cfg.set_value("records", "rounds_won", rounds_won)
	cfg.save(PATH)
