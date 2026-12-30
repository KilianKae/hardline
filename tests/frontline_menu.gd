extends SceneTree
## The campaign page of Frontline's menu: no war yet, a saved one read back from a file,
## giving it up with two clicks, damaged and old saves, coming back from the table, and that
## no page asks for more room than a 1280x720 window has. Writes only to the temp folder.
##
## Run:
##   $GODOT --headless --path . -s res://tests/frontline_menu.gd -- --bot --front-speed=12 --port=25310

func _initialize() -> void:
	change_scene_to_file("res://scenes/frontline_menu.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/frontline_menu_driver.gd") as GDScript).new())
