extends SceneTree
## The volume sliders: buses, GamePause's rows, the start screen's panel and
## Bluffline's own rows (headless):
##
##   $GODOT --headless --path . -s res://tests/sound_test.gd -- --discovery-port=24919

func _initialize() -> void:
	root.add_child.call_deferred((load("res://tests/sound_check.gd") as GDScript).new())
