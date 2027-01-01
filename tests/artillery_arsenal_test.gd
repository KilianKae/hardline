extends SceneTree
## Every Arcline weapon through the real screen: opens the arsenal with TAB,
## walks to the weapon with the arrow keys, takes it with SPACE, slides a
## strike's target, fires, and checks the shot that flew:
##
##   $GODOT --headless --path . -s res://tests/artillery_arsenal_test.gd -- \
##       --port=24922 --arc-bots=1 --arc-timer=60 --arc-seed=7 --arc-warmup=0.2 --arc-no-opener --from=0 --to=31
##
## With a window and --shots=<folder> it saves a picture of the arsenal, of
## each weapon being aimed and of its shot. Four runs of eight weapons on
## four ports take under a minute. Prints `[arc-arsenal]`; exit code 1 on
## failure. tests/artillery_arsenal_check.gd does the work (this launcher
## names no project class: it compiles before the autoloads).

func _initialize() -> void:
	change_scene_to_file("res://scenes/artillery.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/artillery_arsenal_check.gd") as GDScript).new())
