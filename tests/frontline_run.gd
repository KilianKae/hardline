extends SceneTree
## Classic Duels through the real scenes: a win and its reward, a lost life, leaving before a
## reward is taken and coming back, the boss, and running out of lives.
##
## Run:
##   $GODOT --headless --path . -s res://tests/frontline_run.gd -- --bot --front-speed=12 --port=24871

func _initialize() -> void:
	change_scene_to_file("res://scenes/frontline_menu.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/frontline_run_driver.gd") as GDScript).new())
