extends SceneTree
## QUICK PLAY and SkillLadder, end to end (headless, the ladder in memory only):
##   $GODOT --headless --max-fps 60 --path . -s res://tests/slap_ladder_test.gd -- --bot --slap-minutes=1 --port=24843
## Opens a quick table the way the menu does, lets the autopilot play one
## game, then checks: 3 bots at the ladder's level, the game moved the ladder
## once, and the rematch's bots play at the new level. Exit 1 on failure.
## The launcher names no project class; slap_ladder_check.gd does the work.

func _initialize() -> void:
	(func() -> void: root.add_child((load("res://tests/slap_ladder_check.gd") as GDScript).new())).call_deferred()
