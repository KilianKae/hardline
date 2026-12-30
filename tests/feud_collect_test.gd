extends SceneTree
## Collecting in Feudline: trees, stones and spoils, one by one, in a circle and queued. The rules
## first, then the command itself with real mouse and key events (feud_collect_check.gd).
##
##   $GODOT --headless --path . -s res://tests/feud_collect_test.gd
##   (windowed through tools/godot_quiet.sh with --feud-shots=<prefix>: a picture of each stage)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame   # the autoloads must be there before the check compiles
	root.add_child((load("res://tests/feud_collect_check.gd") as GDScript).new())
