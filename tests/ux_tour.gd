extends SceneTree
## Windowed UX tour: one match walked through every screen a player sees,
## with a screenshot of each (test-output/ux_<prefix>_<step>.png): the
## countdown, play, the scoreboard (Tab), the pause menu, the final minute,
## the death screen, the results (twice, awards revealing), the map vote and
## the next countdown. The local player is AI-driven (--bot).
##
##   $GODOT --path . -s res://tests/ux_tour.gd -- --map=reactor --mode=ffa --port=24911 \
##     --bots=5 --bot --ux-prefix=reactor_ffa
##
## Add --ux-res=1920x1080 for a full HD window. This launcher names no
## project class (see tests/ux_tour_run.gd).

func _initialize() -> void:
	change_scene_to_file("res://scenes/arena.tscn")
	_start.call_deferred()

func _start() -> void:
	root.add_child((load("res://tests/ux_tour_run.gd") as GDScript).new())
