extends SceneTree
## Co-op Conquest over the network, through the real scenes. This process hosts with one bot
## hero; two more processes join. One of them leaves during the first battle (a bot takes
## over), comes back by name, and leaves again when the rewards come. Everyone plays until --battles are decided. Checks that all
## screens show the same shared board, that nobody waits for ever, and that no card is lost.
##
## Run:
##   $GODOT --headless --path . -s res://tests/frontline_coop.gd -- --bot --front-war --front-allies=1 --front-speed=30 --port=24881

func _initialize() -> void:
	var joins := "--coop-client" in OS.get_cmdline_user_args()
	change_scene_to_file("res://scenes/frontline_menu.tscn" if joins else "res://scenes/frontline.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/frontline_coop_driver.gd") as GDScript).new())
