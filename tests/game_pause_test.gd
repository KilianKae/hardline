extends SceneTree
## Headless tests for GamePause, pause-aware Net.now(), Audio pause muffle,
## and Proto.P_PAUSE party pause:
##
##   /Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s res://tests/game_pause_test.gd

func _initialize() -> void:
	root.add_child.call_deferred((load("res://tests/game_pause_check.gd") as GDScript).new())
