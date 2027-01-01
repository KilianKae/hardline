class_name BeltConfig
extends RefCounted
## Beltline's own settings and switches (user://belt.cfg), apart from the
## shared Settings (name, port, volumes).
##
## Command line (after `--`, with Settings' --host/--join/--bot/--port/...):
##   --belt                    open Beltline (Games registry flag)
##   --belt-mode=versus|coop   host: friends on both sides, or all on one against a bot commander
##   --belt-skill=<0..2>       host: bot commanders' skill
##   --belt-seed=<n>           host: the first battlefield
##   --belt-start              host: no lobby, the war starts at once
##   --belt-speed=<1..8>       host: sim ticks per tick (tests)
##   --belt-quick              host as QUICK GAME does (SkillLadder's bot)
##   --bot                     a bot commander plays this machine's side

const PATH := "user://belt.cfg"
const LADDER_ID := "belt"
const SKILL_NAMES := ["Easy", "Normal", "Hard"]

static var coop := false
static var skill := 1
static var first_seed := -1
static var start_now := false
static var speed := 1
static var quick := false
## The first-war checklist, until it has been finished once.
static var coach := true
## Test: a client spoils its own copy of the war at this tick (0: never).
static var desync := 0
static var _loaded := false

static func is_quick() -> bool:
	return quick and not Party.active()

static func bot_skill() -> int:
	return SkillLadder.quick_skill(LADDER_ID) if is_quick() else skill

static func ensure() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if not Settings.automated() and cfg.load(PATH) == OK:
		coop = bool(cfg.get_value("match", "coop", coop))
		skill = clampi(int(cfg.get_value("match", "skill", skill)), 0, 2)
		coach = bool(cfg.get_value("help", "coach", true))
	for arg in OS.get_cmdline_user_args():
		var value := arg.get_slice("=", 1) if arg.contains("=") else ""
		match arg.get_slice("=", 0):
			"--belt-mode": coop = value == "coop"
			"--belt-skill": skill = clampi(value.to_int(), 0, 2)
			"--belt-seed": first_seed = maxi(0, value.to_int())
			"--belt-start": start_now = true
			"--belt-speed": speed = clampi(value.to_int(), 1, 8)
			"--belt-quick": quick = true
			"--belt-desync": desync = maxi(0, value.to_int())

static func save() -> void:
	if Settings.automated():
		return
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value("match", "coop", coop)
	cfg.set_value("match", "skill", skill)
	cfg.set_value("help", "coach", coach)
	cfg.save(PATH)
