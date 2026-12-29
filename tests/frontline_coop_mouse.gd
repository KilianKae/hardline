extends SceneTree
## Co-op Conquest by hand: camp buttons, playing, dragging a card to a friend, pointing at
## a unit, the Warcry, claiming a reward and voting, all through mouse and key events.
##
## Run:
##   $GODOT --headless --path . -s res://tests/frontline_coop_mouse.gd -- --front-war --front-allies=1 --front-speed=6 --port=24883

func _initialize() -> void:
	change_scene_to_file("res://scenes/frontline.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/frontline_coop_mouse_driver.gd") as GDScript).new())
