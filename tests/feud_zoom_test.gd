extends SceneTree
## The mouse wheel in a Feudline match: out until the whole valley is on the screen, whatever its
## size, and back in to where the pointer is (feud_zoom_check.gd).
##
##   $GODOT --headless --path . -s res://tests/feud_zoom_test.gd -- --feud-lands=<1..3>
##   (windowed through tools/godot_quiet.sh with --feud-shots=<prefix>: pictures of it)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame   # the autoloads must be there before the check compiles
	root.add_child((load("res://tests/feud_zoom_check.gd") as GDScript).new())
