extends SceneTree
## Host -> pause menu "Leave match" -> main menu -> host again, several times
## in one process (headless, no peers needed):
##
##   $GODOT --headless --path . -s res://tests/session_cycle_test.gd -- --port=24905 --discovery-port=24909 --bots=3 --frag-limit=1 --cycles=4
##
## Every cycle hosts through the menu (as `--host` does), waits for the match
## to run, opens the pause menu and leaves like its button does (one cycle
## during the match-end slow motion, one while the next countdown runs), and
## checks the menu comes back with the autoloads as they were: no session,
## no members or bots, no queued messages, the same signal connections on
## Net / Lan / Pad (nothing duplicated), time scale 1, the menu music, LAN
## discovery listening, the host setup restored, and the node count back to
## the first menu's. Prints one `[cycle]` line; exit code 1 on any failure.
##
## The launcher names no project class (it compiles before the autoloads);
## tests/session_cycle_check.gd does the work.

func _initialize() -> void:
	# A script run counts as automated (Settings): the player's settings file
	# is neither read nor written. --frag-limit=1: bots end matches fast.
	change_scene_to_file("res://scenes/main.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/session_cycle_check.gd") as GDScript).new())
