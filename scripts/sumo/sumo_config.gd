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
##   --sumo-arena=<id>           the first arena (gen, or a classic: stone, garden, frost, lotus, turntable)
##   --sumo-rings=<gen|classic>  generated rings every round (default) or the five classic ones
##   --sumo-seed=<n>             host: the first generated ring's seed (the next ones follow on)
##   --sumo-pattern=<0..3>       marble pattern for this run
##   --sumo-warmup=<sec>         host: warm-up length (tests)

const PATH := "user://sumo.cfg"
const WINS := [3, 5, 7]
const FILL := -1

static var wins := 5
static var bots := FILL
static var first_arena := ""
## "gen": a freshly generated ring every round; "classic": the hand-made five.
static var rings := "gen"
## The first generated seed (-1: random).
static var first_seed := -1
## Tests: --sumo-human=keys|pad, a human model plays the local player by
## sending real key or pad events (200 ms late, keys all-or-nothing).
static var human := ""
## This match came from QUICK PLAY (the menu sets it; anything else clears
## it): bots play at SkillLadder's level and a solo match's result moves it.
static var quick := false
const LADDER_ID := "sumo"

## QUICK PLAY per SkillLadder level (EASY, NORMAL, HARD): [SumoBot skill,
## bots]. Gentler than the custom levels on purpose: a newcomer starts
## against two rookies on a 3-marble ring (round 3: a casual player model
## won 1 round in 60 against 7 easy bots; round 4 kept rung 1 to two easy
## bots, where a casual model won 14% of rounds against three, and the top
## rung to three normal bots: a good model won 8% against four).
const QUICK_LADDER := [[SumoBot.ROOKIE, 2], [0, 2], [1, 3]]

## Quick play is a short match (first to QUICK_WINS): a newcomer sees a
## result sooner, and the underdog's odds are better than over a long one.
const QUICK_WINS := 3

## QUICK PLAY's rules apply (never in a party, even if a stale flag says so).
static func is_quick() -> bool:
	return quick and not Party.active()

static func match_wins() -> int:
	return QUICK_WINS if is_quick() else wins

## The bot skill the host gives its bots (SumoBot's: 0 easy, 1 normal, 2 hard, 3 rookie).
static func bot_skill() -> int:
	return int(QUICK_LADDER[SkillLadder.quick_skill(LADDER_ID)][0]) if is_quick() else Settings.bot_skill

## How many bots the host fills in (FILL: every empty seat).
static func bot_count() -> int:
	return int(QUICK_LADDER[SkillLadder.quick_skill(LADDER_ID)][1]) if is_quick() else bots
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
		rings = "classic" if str(cfg.get_value("match", "rings", rings)) == "classic" else "gen"
	for arg in OS.get_cmdline_user_args():
		var eq := arg.find("=")
		var key := arg if eq < 0 else arg.substr(0, eq)
		var value := "" if eq < 0 else arg.substr(eq + 1)
		match key:
			"--sumo-wins": wins = _wins(value.to_int())
			"--sumo-bots":
				bots = clampi(value.to_int(), -1, 7)
				_args_bots = true
			"--sumo-arena":
				first_arena = value
				rings = "classic"
			"--sumo-rings": rings = "classic" if value == "classic" else "gen"
			"--sumo-seed": first_seed = maxi(0, value.to_int())
			"--sumo-pattern": pattern = clampi(value.to_int(), 0, MarbleConfig.PATTERNS.size() - 1)
			"--sumo-warmup": warmup = maxf(0.5, value.to_float())
			"--sumo-human": human = value if value in ["keys", "pad"] else "keys"
			# Tests: host as QUICK PLAY does (SkillLadder's bots, a short match).
			"--sumo-quick": quick = true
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
	cfg.set_value("match", "rings", rings)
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
