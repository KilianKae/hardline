class_name DiceConfig
extends RefCounted
## Bluffline's own settings (user://dice.cfg), kept apart from the shooter's
## Settings. The player name, LAN port, volumes and the generic test
## switches (--host, --join, --bot, --quit-after, --screenshot) stay in
## Settings.
##
## Command line (after `--`):
##   --dice                 open Bluffline instead of Hardline
##   --dice-bots=<0..7>     AI players at the table (automated runs default to 3)
##   --dice-skill=<0..2>    bot skill: easy, normal, hard
##   --dice-start=<1..5>    dice per player
##   --dice-wild / --dice-no-wild    1s are wild
##   --dice-exact / --dice-no-exact  the SPOT ON call
##   --dice-hotseat=<2..6>  pass-the-pad players on this machine
##   --dice-warmup=<sec>    seconds before the first roll (tests)
##   --dice-speed=<x>       play every phase x times faster (tests)
##   --dice-matches=<n>     quit after n finished matches (tests)

const PATH := "user://dice.cfg"

static var bots := 3
static var skill := 1
## This table came from QUICK GAME (not in a party): the bots play at the
## SkillLadder level, and a finished match against bots moves the ladder.
## Never saved.
static var quick := false
## When QUICK GAME was pressed (ticks ms; 0 = not from the menu): the game
## logs how long until your first move and the first reveal.
static var quick_pressed_ms := 0
## Dice each at the start; 0 = auto (5 for 2-4P, 4 for 5-6P, 3 for 7-8P).
static var start_dice := 0
static var wild := true
static var exact := true
static var hotseat := 1
static var warmup := -1.0
static var speed := 1.0
static var matches := 0
## Tests: seconds the --bot autopilot sits on each move (a human's pace).
static var think := 1.0
## Tests: a human model plays the local seat with key presses (-1 = off).
static var human := -1
## Tests: hold the podium this many real seconds (0 = the normal 14 s).
static var podium := 0.0
## Tests: save a screenshot at the moments that matter (your turn, each
## verdict, the podium) to <shots>_<moment>_<n>.png. Windowed runs only.
static var shots := ""
## Pass-the-pad: the names of players 2-6 at this screen (player 1 is the
## profile name).
static var guest_names := PackedStringArray(["", "", "", "", ""])
static var _loaded := false
static var _launch := false

static func ensure() -> void:
	if _loaded:
		return
	_loaded = true
	if not Settings.automated():
		var cfg := ConfigFile.new()
		if cfg.load(PATH) == OK:
			bots = clampi(int(cfg.get_value("dice", "bots", bots)), 0, 7)
			skill = clampi(int(cfg.get_value("dice", "skill", skill)), 0, 2)
			start_dice = clampi(int(cfg.get_value("dice", "start2", start_dice)), 0, DiceRules.MAX_DICE)
			wild = bool(cfg.get_value("dice", "wild", wild))
			exact = bool(cfg.get_value("dice", "exact", exact))
			var gn: Variant = cfg.get_value("dice", "guests", guest_names)
			if gn is PackedStringArray and (gn as PackedStringArray).size() == 5:
				guest_names = gn
	for arg in OS.get_cmdline_user_args():
		var key := arg.get_slice("=", 0)
		var value := arg.substr(key.length() + 1)
		match key:
			"--dice": _launch = true
			"--dice-bots": bots = clampi(value.to_int(), 0, 7)
			"--dice-skill": skill = clampi(value.to_int(), 0, 2)
			"--dice-start": start_dice = clampi(value.to_int(), 0, DiceRules.MAX_DICE)
			"--dice-wild": wild = true
			"--dice-no-wild": wild = false
			"--dice-exact": exact = true
			"--dice-no-exact": exact = false
			"--dice-hotseat": hotseat = clampi(value.to_int(), 1, 6)
			"--dice-warmup": warmup = value.to_float()
			"--dice-speed": speed = clampf(value.to_float(), 0.25, 20.0)
			"--dice-matches": matches = maxi(0, value.to_int())
			"--dice-think": think = clampf(value.to_float(), 0.2, 30.0)
			"--dice-human": human = clampi(value.to_int(), 0, 2)
			"--dice-podium": podium = maxf(0.0, value.to_float())
			"--dice-quick": quick = true  # tests: a QUICK GAME table (SkillLadder bots)
			"--dice-shots": shots = value  # tests: screenshots at the moments (path prefix)

static func wants_launch() -> bool:
	ensure()
	return _launch

## The name of pass-the-pad player n (2-6): typed in the menu, else "Player n".
static func guest_name(n: int) -> String:
	var typed := guest_names[n - 2].strip_edges() if n >= 2 and n - 2 < guest_names.size() else ""
	return typed if typed != "" else "Player %d" % n

## Dice each for a table of n players: auto keeps matches brisk across table
## sizes (5 for 2-4P, 4 for 5-6P, 3 for 7-8P).
static func dice_for(n: int) -> int:
	if start_dice > 0:
		return start_dice
	if n >= 7:
		return 3
	if n >= 5:
		return 4
	return 5

static func save() -> void:
	if Settings.automated():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("dice", "bots", bots)
	cfg.set_value("dice", "skill", skill)
	cfg.set_value("dice", "start2", start_dice)
	cfg.set_value("dice", "wild", wild)
	cfg.set_value("dice", "exact", exact)
	cfg.set_value("dice", "guests", guest_names)
	cfg.save(PATH)

## The bots' level for the table being set up: the ladder's in a quick game,
## the chosen one otherwise.
static func bot_skill() -> int:
	return SkillLadder.quick_skill("dice") if quick else skill
