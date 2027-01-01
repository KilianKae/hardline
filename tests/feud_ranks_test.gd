extends SceneTree
## Who stands in front in Feudline: the ranks of a march and of a drawn line, turned with L and with
## the wheel. The rules first, then with real mouse and key events (feud_ranks_check.gd).
##
##   $GODOT --headless --path . -s res://tests/feud_ranks_test.gd
##   (windowed through tools/godot_quiet.sh with --feud-shots=<prefix>: pictures)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame   # the autoloads must be there before the check compiles
	root.add_child((load("res://tests/feud_ranks_check.gd") as GDScript).new())
