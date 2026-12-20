extends SceneTree
## The start screen with keyboard / pad only (headless):
##
##   $GODOT --headless --path . -s res://tests/start_screen_test.gd -- --discovery-port=25459
##
## Every Games.LIST entry has a card; arrow presses (ui_left/right/up/down,
## what keys, D-pad and stick send) reach every card and the PARTY panel's
## buttons without getting stuck; Enter (ui_accept) on a card opens that
## game's own menu; a LAN party started from the panel shows its member list
## and START. Prints one `[start]` line; exit code 1 on failure.

func _initialize() -> void:
	change_scene_to_file("res://scenes/games_hub.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/start_screen_check.gd") as GDScript).new())
