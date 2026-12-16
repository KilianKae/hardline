extends SceneTree
## Deterministic check of the host's shot and hit validation (headless, no
## network peers needed: the host's own player and one host bot go through
## the same MatchServer.handle as every client):
##
##   $GODOT --headless --path . -s res://tests/arsenal_test.gd -- --map=arena --port=24752 --bots=1
##
## Places the local player (the shooter) and a bot (the target) in the open,
## then forges SHOT and HIT messages: an honest hit must land; a wrong or
## reused pellet, a hit off the pellet's line, sooner than the bullet could
## fly, after the shot expired, behind a wall, where the target never was, a
## sniper shot without a charge, a shot from far off and a stale life must be
## rejected; hits during a spawn shield or dash i-frames must be turned away
## (no damage); a hit on an unknown shot is ignored. Prints one `[arsenal]`
## line; exit code 1 on any failure.
##
## This launcher names no project class: a -s script compiles before the
## autoloads exist, so the checks (tests/arsenal_check.gd) load later.

func _initialize() -> void:
	var settings := root.get_node("Settings")
	settings.set("quit_after", 0.0)
	settings.set("bot", false)
	change_scene_to_file("res://scenes/arena.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/arsenal_check.gd") as GDScript).new())
