extends SceneTree
## Frontline mouse playtest: aims by clicking, by double-clicking and by dragging, and
## checks the server got the target picked. Headless, or windowed with --shots=<dir>.
##   $GODOT --headless --path . -s res://tests/frontline_aim.gd -- --front-seats=2 --front-seed=5 --front-warmup=0.1 --port=24873

func _initialize() -> void:
	change_scene_to_file("res://scenes/frontline.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/frontline_aim_driver.gd") as GDScript).new())
