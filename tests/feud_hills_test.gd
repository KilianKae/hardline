extends SceneTree
## Feudline's landscapes with hills: fair, open to armies, fit to build on, and what height is worth; then the
## pointer and the camera on them, in a real match scene.
##
##   $GODOT --headless --path . -s res://tests/feud_hills_test.gd

func _initialize() -> void:
	root.add_child.call_deferred((load("res://tests/feud_hills_check.gd") as GDScript).new())
