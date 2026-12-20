extends SceneTree
## Bluffline's rules, bots and host authority, headless (no network):
##
##   $GODOT --headless --path . -s res://tests/dice_rules_test.gd
##
## The checks run in tests/dice_check.gd, a node added once the autoloads
## are up. Exit code 1 on any failure.

func _initialize() -> void:
	root.add_child.call_deferred((load("res://tests/dice_check.gd") as GDScript).new())
