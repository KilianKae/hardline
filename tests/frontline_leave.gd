extends SceneTree
## Leaving a Frontline table: opens the real scene, pauses with Escape, presses the
## real LEAVE TABLE button, and expects the menu, no session and an unfrozen tree.
##
## Run:
##   $GODOT --headless --path . -s res://tests/frontline_leave.gd -- --front-seats=2 --port=24873

func _initialize() -> void:
	change_scene_to_file("res://scenes/frontline.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/frontline_leave_driver.gd") as GDScript).new())
