extends SceneTree
## Plays the opening of a Feudline match with real mouse and key events (feud_play_check.gd):
## choosing, building, training, groups, marching, pausing, the small map and the result screen.
##
##   $GODOT --headless --path . -s res://tests/feud_play_test.gd
##   (windowed through tools/godot_quiet.sh with --feud-shots=<prefix>: a picture of each stage)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame   # the autoloads must be there before the check compiles
	root.add_child((load("res://tests/feud_play_check.gd") as GDScript).new())
