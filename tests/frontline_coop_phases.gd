extends SceneTree
## The campaign's host on its own, with players that exist only as numbers: every phase
## between battles, alone and together, with votes, time-outs, forged numbers, people who
## leave, come back or join late, and wars saved and resumed at every step.
##
## Run:
##   $GODOT --headless --path . -s res://tests/frontline_coop_phases.gd -- --front-war --front-speed=1

func _initialize() -> void:
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/frontline_coop_phases_driver.gd") as GDScript).new())
