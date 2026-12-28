extends SceneTree
## Frontline human-model end-to-end playtest: opens the real `scenes/frontline.tscn`
## and drives the local seat ONLY through Input.parse_input_event keystrokes.
##
## Run:
##   $GODOT --headless --path . -s res://tests/frontline_human.gd -- --front-seats=2 --front-speed=8 --front-warmup=0.1 --port=24872

func _initialize() -> void:
	change_scene_to_file("res://scenes/frontline.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/frontline_human_driver.gd") as GDScript).new())
