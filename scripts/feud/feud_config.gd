class_name FeudConfig
extends RefCounted
## Feudline's own settings (user://feud.cfg). Shared ones (volumes, --quit-after, --screenshot)
## live in Settings.
##
## Command line (after `--`):
##   --feud                 open Feudline's menu instead of Hardline
##   --feud-play            straight into a match (with --feud)
##   --feud-skill=<0..2>    the rival: easy, normal, hard
##   --feud-seed=<n>        fixed luck (tests)
##   --feud-nofog           both sides see everything
##   --feud-valley=<0..3>   where: any, the Three Fords, Kingswood, the Broad Ford
##   --feud-watch           a bot plays your side too
##   --feud-skip=<min>      bots play the first minutes before you see anything (tests, screenshots)
##   --feud-speed=<x>       game speed (tests)
##   --feud-look=<x,y,dist> where the camera starts, in metres (screenshots)

const PATH := "user://feud.cfg"
const LADDER_ID := "feud"
const SKILL_NAMES := ["Easy", "Normal", "Hard"]

static var skill := 0
static var fog := true             # you see only what your men see
static var valley := 0            # 0: a different one each time, else FeudMap.VALLEYS + 1
static var guide := true          # the first steps, shown until a match is won
static var wins := 0
static var seed := 0
static var watch := false
static var skip := 0.0
static var speed := 1.0
static var play := false
static var look := Vector3.ZERO
static var quick := false         # the next match uses and reports to the SkillLadder
static var _loaded := false

static func ensure() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if not Settings.automated() and cfg.load(PATH) == OK:
		skill = clampi(int(cfg.get_value("match", "skill", skill)), 0, 2)
		fog = bool(cfg.get_value("match", "fog", fog))
		valley = clampi(int(cfg.get_value("match", "valley", valley)), 0, FeudMap.VALLEYS.size())
		guide = bool(cfg.get_value("match", "guide", guide))
		wins = int(cfg.get_value("stats", "wins", 0))
	for arg in OS.get_cmdline_user_args():
		var value := arg.get_slice("=", 1) if arg.contains("=") else ""
		match arg.get_slice("=", 0):
			"--feud-skill": skill = clampi(value.to_int(), 0, 2)
			"--feud-seed": seed = value.to_int()
			"--feud-nofog": fog = false
			"--feud-valley": valley = clampi(value.to_int(), 0, FeudMap.VALLEYS.size())
			"--feud-watch": watch = true
			"--feud-skip": skip = clampf(value.to_float(), 0.0, 40.0)
			"--feud-speed": speed = clampf(value.to_float(), 0.1, 20.0)
			"--feud-play": play = true
			"--feud-look":
				var p := value.split_floats(",")
				if p.size() == 3:
					look = Vector3(p[0], p[1], p[2])

static func rival_skill() -> int:
	return SkillLadder.quick_skill(LADDER_ID) if quick else skill

static func pick_valley(luck: int) -> int:
	if valley > 0:
		return valley - 1
	return 0 if seed != 0 else luck % FeudMap.VALLEYS.size()   # a fixed seed (tests) stays where it was

static func save() -> void:
	if Settings.automated():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("match", "skill", skill)
	cfg.set_value("match", "fog", fog)
	cfg.set_value("match", "valley", valley)
	cfg.set_value("match", "guide", guide)
	cfg.set_value("stats", "wins", wins)
	cfg.save(PATH)
