extends SceneTree
## Crownline human-model playtest: opens the real table scene and plays the
## local seat ONLY through Input.parse_input_event (keys, or pad buttons and
## stick), with human reaction times and a beginner's strategy. See
## tests/president_human_driver.gd for the model and what it measures.
##
##   $GODOT --headless --path . -s res://tests/president_human.gd -- --pres-seats=5 --pres-skill=0
##   ... -- --pad                     play with a gamepad (D-pad / stick, A, X, Y, LB/RB, Start)
##   ... -- --shots=test-output/ph    windowed: save screenshots at key moments
##   ... -- --verbose                 one line per turn
##   ... -- --probe-swap-enter        on the first card swap, press Enter first (what the hint says)
##   ... -- --hseed=<n>               the human model's own random seed
## Parallel runs: add --port=<p> --discovery-port=<q> per process.
## Prints [human-turn] / [human-round] lines and one [human-summary] line,
## then the game's own [pres-summary] / [pres-host-summary].

func _initialize() -> void:
	change_scene_to_file("res://scenes/president.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/president_human_driver.gd") as GDScript).new())
