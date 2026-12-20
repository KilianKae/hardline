class_name SkillLadder
extends RefCounted
## The bot level QUICK PLAY uses, per game, adapting to how you do.
##
## A newcomer's first quick game in any game is against EASY bots. Win a
## match and the next quick game steps up a level (to HARD at most); lose
## two in a row and it steps back down (to EASY at least). Custom games keep
## the level the player picks; only quick play reads the ladder.
##
## Levels: 0 easy, 1 normal, 2 hard (map them to the game's own names).
##
## A game uses it in two places:
##   var skill := SkillLadder.quick_skill("golf")     # when quick play starts
##   SkillLadder.report("golf", won)                  # at the match's end, for
##                                                    # the local player, only
##                                                    # if the match was a quick
##                                                    # game against bots
## Persisted in user://skill_ladder.cfg, one section per game id.

const PATH := "user://skill_ladder.cfg"
const EASY := 0
const NORMAL := 1
const HARD := 2
## Losses in a row that step the level down.
const STEP_DOWN_AFTER := 2

static var _cfg: ConfigFile
## Off in tests and automated runs (set by Settings, or by the test itself).
static var persist := true

static func _load() -> ConfigFile:
	if _cfg == null:
		_cfg = ConfigFile.new()
		_cfg.load(PATH)  # missing file: an empty ladder
	return _cfg

## The level the next quick game of `game_id` should use.
static func quick_skill(game_id: String) -> int:
	return clampi(int(_load().get_value(game_id, "level", EASY)), EASY, HARD)

## How the local player's quick match of `game_id` ended. Returns the new level.
static func report(game_id: String, won: bool) -> int:
	var cfg := _load()
	var level := quick_skill(game_id)
	var losses := int(cfg.get_value(game_id, "losses", 0))
	if won:
		level = mini(level + 1, HARD)
		losses = 0
	else:
		losses += 1
		if losses >= STEP_DOWN_AFTER:
			level = maxi(level - 1, EASY)
			losses = 0
	cfg.set_value(game_id, "level", level)
	cfg.set_value(game_id, "losses", losses)
	cfg.set_value(game_id, "played", int(cfg.get_value(game_id, "played", 0)) + 1)
	if persist:
		cfg.save(PATH)
	return level

## A short label for menus ("EASY BOTS"), so the player sees the level.
static func label(game_id: String) -> String:
	return ["EASY", "NORMAL", "HARD"][quick_skill(game_id)] + " BOTS"

## Tests: forget the ladder (in memory only).
static func reset_for_tests() -> void:
	_cfg = ConfigFile.new()
	persist = false
