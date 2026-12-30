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
##   --front-lesson          the hosted table is the tutorial (with --host: straight into it)
##   --front-war             the hosted table is a campaign (with --host: straight into its warcamp)
##   --front-allies=<0..3>   its bot heroes at the start
##   --front-grade=<0..2>    its difficulty: story, normal, heroic
##   --front-act=<0..2>      a new campaign starts in this act (tests; --front-seed also fixes its map)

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
static var run: FrontRun          # the Classic Duels in progress, or null
static var conquest := false      # the next table plays `run`
static var lesson := false        # the next table is the tutorial (FrontLesson)
static var lesson_done := false   # it was won once: the menu no longer points at it
static var war: FrontWar          # the campaign in progress, or null
static var war_lost := false      # a campaign was saved, but could not be read
static var warband := false       # the next hosted table plays `war`
static var act := 0               # where a new campaign starts
static var page := "home"         # the menu page to come back to
static var allies := 0
static var grade := 1
static var wars_won := 0
static var war_best := -1         # the hardest grade a war was won on
static var act_best := -1         # the furthest act reached
static var _loaded := false
static var _launch := false

static func bot_skill() -> int:
	return SkillLadder.quick_skill(LADDER_ID) if quick else skill

## Seats of the next table: a quick game is one duel, and grows with the players who join.
static func table_seats() -> int:
	return 2 if quick_match or conquest or lesson else FrontSim.even_seats(seats)

static func ensure() -> void:
	if _loaded:
		return
	_loaded = true
	if not Settings.automated():
		var cfg := ConfigFile.new()
		if cfg.load(PATH) == OK:
			read(cfg)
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
			"--front-lesson": lesson = true
			"--front-war": warband = true
			"--front-allies": allies = clampi(value.to_int(), 0, FrontWar.MAX_HEROES - 1)
			"--front-grade": grade = clampi(value.to_int(), 0, 2)
			"--front-act": act = clampi(value.to_int(), 0, FrontCampaign.ACTS.size() - 1)
			"--front-quick":
				quick = true
				quick_match = true

## Everything from a settings file. A run or a war that cannot be played is left out.
static func read(cfg: ConfigFile) -> void:
	seats = FrontSim.even_seats(int(cfg.get_value("frontline", "seats", seats)))
	skill = clampi(int(cfg.get_value("frontline", "skill", skill)), 0, 2)
	deck = clampi(int(cfg.get_value("frontline", "deck", deck)), 0, 3)
	pace = clampi(int(cfg.get_value("frontline", "pace", pace)), 0, 2)
	matches_won = int(cfg.get_value("records", "matches_won", 0))
	rounds_won = int(cfg.get_value("records", "rounds_won", 0))
	conquests_won = int(cfg.get_value("records", "conquests_won", 0))
	lesson_done = bool(cfg.get_value("records", "lesson_done", false))
	wars_won = int(cfg.get_value("records", "wars_won", 0))
	war_best = clampi(int(cfg.get_value("records", "war_best", -1)), -1, FrontWar.GRADES.size() - 1)
	act_best = clampi(int(cfg.get_value("records", "act_best", -1)), -1, FrontCampaign.ACTS.size() - 1)
	allies = clampi(int(cfg.get_value("war", "allies", allies)), 0, FrontWar.MAX_HEROES - 1)
	grade = clampi(int(cfg.get_value("war", "grade", grade)), 0, FrontWar.GRADES.size() - 1)
	var duels: Variant = cfg.get_value("conquest", "run", {})
	run = FrontRun.from_dict(duels) if duels is Dictionary and not duels.is_empty() else null
	var saved: Variant = cfg.get_value("war", "war", {})
	war = FrontWar.from_dict(saved) if saved is Dictionary and not saved.is_empty() else null
	war_lost = war == null and not (saved is Dictionary and saved.is_empty())

static func write(cfg: ConfigFile) -> void:
	cfg.set_value("frontline", "seats", seats)
	cfg.set_value("frontline", "skill", skill)
	cfg.set_value("frontline", "deck", deck)
	cfg.set_value("frontline", "pace", pace)
	cfg.set_value("records", "matches_won", matches_won)
	cfg.set_value("records", "rounds_won", rounds_won)
	cfg.set_value("records", "conquests_won", conquests_won)
	cfg.set_value("records", "lesson_done", lesson_done)
	cfg.set_value("records", "wars_won", wars_won)
	cfg.set_value("records", "war_best", war_best)
	cfg.set_value("records", "act_best", act_best)
	cfg.set_value("war", "allies", allies)
	cfg.set_value("war", "grade", grade)
	if run != null and not run.over:
		cfg.set_value("conquest", "run", run.to_dict())
	if war_going():
		cfg.set_value("war", "war", war.to_dict())

## True if there is a war to come back to.
static func war_going() -> bool:
	return war != null and war.begun and not war.over

## A campaign that nobody has marched in yet.
static func new_war() -> FrontWar:
	war = FrontWar.create(grade, seed)
	if act > 0:
		war.act = act
		war.open_roads()
	return war

static func turn_seconds() -> float:
	ensure()
	return PACE_SECONDS[pace]

static func wants_launch() -> bool:
	ensure()
	return _launch

static func save() -> void:
	if war != null and war.begun:
		act_best = maxi(act_best, war.act)
	if Settings.automated():
		return
	var cfg := ConfigFile.new()
	write(cfg)
	cfg.save(PATH)
