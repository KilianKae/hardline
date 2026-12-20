extends SceneTree
## A human model plays Arcline through real input, against bots:
##
##   $GODOT --headless --path . -s res://tests/artillery_human_test.gd -- \
##       --port=24921 --arc-bots=1 --arc-skill=0 --arc-warmup=1 --human=keys --human-matches=2
##
## tests/artillery_human_check.gd does the work (this launcher names no
## project class: it compiles before the autoloads). Prints `[arc-human]`.

func _initialize() -> void:
	change_scene_to_file("res://scenes/artillery.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/artillery_human_check.gd") as GDScript).new())
