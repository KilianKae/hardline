extends SceneTree
## Bluffline's first 30 seconds, through the real menus with real key presses:
## the start screen, the BLUFFLINE card (Enter), the Bluffline menu, QUICK
## GAME (Enter), then the table with a model of a person in the seat
## (--dice-human). Each step waits a person's reaction time.
##
##   $GODOT --path . -s res://tests/dice_first_fun_test.gd -- --dice-human=1 --discovery-port=24847
##
## Prints `[first-fun]` (the card and QUICK GAME presses) and the game's
## `[dice-first]` lines (your first move, the first reveal); quits after the
## first reveal.

func _initialize() -> void:
	change_scene_to_file("res://scenes/games_hub.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/dice_first_fun_check.gd") as GDScript).new())
