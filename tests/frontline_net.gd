extends SceneTree
## A whole match over the network: this process hosts a table for four, a second one joins,
## both play through the real scene. Checks that nobody's play is refused and that both
## screens agree on every duel's rival and result.
##
## Run:
##   $GODOT --headless --path . -s res://tests/frontline_net.gd -- --bot --front-seats=4 --front-speed=10 --front-warmup=8 --port=24879

func _initialize() -> void:
	var joins := "--net-client" in OS.get_cmdline_user_args()
	change_scene_to_file("res://scenes/frontline_menu.tscn" if joins else "res://scenes/frontline.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/frontline_net_driver.gd") as GDScript).new())
