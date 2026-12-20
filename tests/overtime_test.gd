extends SceneTree
## Sudden-death overtime (GameMode.start_overtime, headless, host bots only):
##
##   $GODOT --headless --path . -s res://tests/overtime_test.gd -- --mode=ffa --map=arena --port=24905 --bots=3
##   (also --mode=tdm, koth or gun)
##
## Three matches in a row on one host. 1: time runs out with the top score
## shared: the match plays on for GameMode.OVERTIME seconds, every peer's
## ModeView and the HUD's goal line say OVERTIME, and the first score that
## breaks the tie ends it (winner the one who scored, end reason
## "overtime"). 2: the tie holds through the overtime: the match ends when
## it runs out (reason "time"). 3: a clear leader when time runs out: no
## overtime at all. Prints one `[overtime]` line; exit code 1 on failure.
## `--hold` stays 10 s in the first overtime (for a joined client's
## screenshots).

func _initialize() -> void:
	change_scene_to_file("res://scenes/arena.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/overtime_check.gd") as GDScript).new())
