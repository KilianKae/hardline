extends SceneTree
## The tutorial through the real scenes: every page in its order, the moves it refuses, a win,
## a lost match that starts again, and a table that is an ordinary one afterwards.
##
## Run:
##   $GODOT --headless --path . -s res://tests/frontline_lesson.gd -- --front-speed=8 --port=25313

func _initialize() -> void:
	change_scene_to_file("res://scenes/frontline_menu.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/frontline_lesson_driver.gd") as GDScript).new())
