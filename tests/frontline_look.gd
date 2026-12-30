extends SceneTree
## Opens a Frontline scene and saves what it looks like at the given seconds, also when
## the window is covered (macOS stops drawing covered windows; this draws anyway).
##   tools/godot_quiet.sh --path . --resolution 1600x900 -s res://tests/frontline_look.gd \
##     -- --look=frontline_menu --at=3,6 --out=/abs/dir/menu
## --look=frontline plays the table (add --bot --front-seats=2, or --bot --front-war);
## --page=<campaign|duels|custom|join|howto> opens that page of the menu.
## --war=<act>,<stops>,<heroes>[,<grade>[,<wars won>]] shows it with a war under way (never saved),
## for example --war=1,4,3 with four stops of Act II behind three heroes. --press=<text> clicks a button.
## --look=frontline --front-war --war=0,1,1 --step=<road|spoils|shrine|rest|market|event|battle> (no --bot)
## shows the campaign's own screens: the war marches on until it waits for that.
## --end=<win|loss|fall> decides that battle after five seconds (fall: with the last life) and moves on six later.

func _initialize() -> void:
	var scene := "frontline_menu"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--look="):
			scene = a.substr(7)
	change_scene_to_file("res://scenes/%s.tscn" % scene)
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/frontline_look_driver.gd") as GDScript).new())
