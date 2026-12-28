extends SceneTree
## Acts out a fixed list of cards on both sides, to look at Frontline's effects.
## --show=<name> picks the list in frontline_showcase_driver.gd; every fifth frame is saved:
##   tools/godot_quiet.sh --path . --resolution 1280x720 --fixed-fps 30 -s res://tests/frontline_showcase.gd \
##     -- --front-seats=2 --front-warmup=0.1 --port=24875 --show=fire --shots=/abs/dir

func _initialize() -> void:
	change_scene_to_file("res://scenes/frontline.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/frontline_showcase_driver.gd") as GDScript).new())
