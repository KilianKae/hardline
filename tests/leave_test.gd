extends SceneTree
## Players leaving with things the match tracks (headless, no peers needed:
## host bots leave the way a human's seat empties, MatchServer._remove_bot
## then fill_bots):
##
##   $GODOT --headless --path . -s res://tests/leave_test.gd -- --mode=koth --map=arena --port=24905 --bots=4
##
## In King of the Hill one bot is made to hold the rocket launcher (with the
## power weapon pad waiting on it), a power-up, a bounty and the live hill,
## alone; then it leaves. The host must forget it everywhere (arsenal arms,
## mode stats, hill holder, snapshot rows, the host's own view: player node,
## power-up holders, mode flags), restart the power weapon countdown, and a
## bot must take the seat. A second bot leaves in the middle of the map vote
## after voting: the vote still closes and the next match starts. Prints one
## `[leave]` line; exit code 1 on any failure (errors show in the log).

func _initialize() -> void:
	change_scene_to_file("res://scenes/arena.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/leave_check.gd") as GDScript).new())
