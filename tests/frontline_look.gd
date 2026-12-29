extends SceneTree
## Opens a Frontline scene and saves what it looks like at the given seconds, also when
## the window is covered (macOS stops drawing covered windows; this draws anyway).
##   tools/godot_quiet.sh --path . --resolution 1600x900 -s res://tests/frontline_look.gd \
##     -- --look=frontline_menu --at=3,6 --out=/abs/dir/menu
## --look=frontline plays the table (add --bot --front-seats=2, or --bot --front-war);
## --page=<conquest|...> opens that page of the menu.

func _initialize() -> void:
	var scene := "frontline_menu"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--look="):
			scene = a.substr(7)
	change_scene_to_file("res://scenes/%s.tscn" % scene)
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/frontline_look_driver.gd") as GDScript).new())
