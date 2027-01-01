class_name ArcConfig
extends RefCounted
## Arcline's own settings (user://artillery.cfg), apart from the shooter's
## Settings. The player name, LAN port, volumes and the generic test
## switches (--host, --join, --bot, --quit-after, --screenshot) stay there.
##
## Command line (after `--`):
##   --artillery            open Arcline instead of Hardline
##   --arc-bots=<0..7>      AI cannons (automated runs default to 1)
##   --arc-skill=<0..2>     bot skill: easy, normal, hard
##   --arc-wins=<1..5>      round wins that take the match
##   --arc-timer=<s>        seconds per turn (8..60)
##   --arc-hotseat=<2..8>   pass-the-pad: this many players share this machine
##   --arc-warmup=<s>       warm-up length (tests)
##   --arc-seed=<n>         first round's terrain seed (tests, screenshots)
##   --arc-flood=<n>        turns per cannon before the flood (tests, screenshots)
##   --arc-boomshots=<path> save frames 0.05, 0.25 and 0.6 s after each blast
##                          (<path>_<n>.png; looking at impacts while tuning)
##   --arc-force-shell=<k>  bots fire this shell whenever they have one (looks)
##   --arc-style=<0..3>     every round on this terrain style (looks)
##   --arc-no-opener        no opening near miss (tests that time the first hit)
##   --arc-simultaneous     all cannons aim and fire at once

const PATH := "user://artillery.cfg"

static var bots := 3
static var skill := 1
## Round wins that take a match: 2 by default (a 3-cannon match is about
## 3 rounds, 3-4 minutes); custom games go up to 5.
static var wins := 2
static var timer := 20
## Simultaneous turns: everyone aims concurrently, then all shells fire together.
static var simultaneous := false
## Pass-the-pad players on this machine (1: just you).
static var hotseat := 1
static var warmup := -1.0
static var seed_v := 0
## Terrain style for every round (-1: rotate, from a random first one).
static var style := -1
## Alone against bots, the match opens with a bot's near miss on you.
static var opener := true
static var boomshots := ""
## This match came from QUICK PLAY: bots use the SkillLadder level, and the
## match's end is reported to it (never saved).
static var quick := false
## Time to first fun (ms, engine clock): the menu's PLAY press. 0: none yet.
static var play_ms := 0
static var _timed := {}

## Prints `[arc-time] <what> <ms since PLAY>` once per run per `what`.
static func mark(what: String) -> void:
	if play_ms <= 0 or _timed.has(what):
		return
	_timed[what] = true
	print("[arc-time] %s %.2f s after PLAY" % [what, (Time.get_ticks_msec() - play_ms) / 1000.0])
static var _loaded := false

## The bots' level for the match being set up.
static func bot_skill() -> int:
	return SkillLadder.quick_skill("artillery") if quick else skill

static func ensure() -> void:
	if _loaded:
		return
	_loaded = true
	if not Settings.automated():
		var cfg := ConfigFile.new()
		if cfg.load(PATH) == OK:
			bots = clampi(int(cfg.get_value("artillery", "bots", bots)), 0, 7)
			skill = clampi(int(cfg.get_value("artillery", "skill", skill)), 0, 2)
			wins = clampi(int(cfg.get_value("artillery", "wins", wins)), 1, 5)
			timer = clampi(int(cfg.get_value("artillery", "timer", timer)), 8, 60)
			simultaneous = bool(cfg.get_value("artillery", "simultaneous", simultaneous))
	else:
		bots = 1
	for arg in OS.get_cmdline_user_args():
		var key := arg.get_slice("=", 0)
		var value := arg.substr(key.length() + 1)
		match key:
			"--arc-bots": bots = clampi(value.to_int(), 0, 7)
			"--arc-skill": skill = clampi(value.to_int(), 0, 2)
			"--arc-wins": wins = clampi(value.to_int(), 1, 5)
			"--arc-timer": timer = clampi(value.to_int(), 8, 60)
			"--arc-hotseat": hotseat = clampi(value.to_int(), 1, 8)
			"--arc-warmup": warmup = value.to_float()
			"--arc-seed": seed_v = value.to_int()
			"--arc-boomshots": boomshots = value
			"--arc-force-shell": ArcBot.force_shell = clampi(value.to_int(), 0, ArcSim.Shell.size() - 1)
			"--arc-flood": ArcSim.flood_override = clampi(value.to_int(), 1, 20)
			"--arc-style": style = clampi(value.to_int(), 0, 3)
			"--arc-no-opener": opener = false
			"--arc-simultaneous": simultaneous = true

static func save() -> void:
	if Settings.automated():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("artillery", "bots", bots)
	cfg.set_value("artillery", "skill", skill)
	cfg.set_value("artillery", "wins", wins)
	cfg.set_value("artillery", "timer", timer)
	cfg.set_value("artillery", "simultaneous", simultaneous)
	cfg.save(PATH)
