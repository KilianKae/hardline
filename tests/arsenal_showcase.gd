extends SceneTree
## Windowed visual check of the arsenal (power-up auras, overshield, the HUD
## badge and pad countdowns, rockets, bullets): host bots fight, the local
## player is AI-driven; a few seconds in, three players get a power-up each
## and the local player the rocket launcher, then screenshots are taken:
##
##   $GODOT --path . -s res://tests/arsenal_showcase.gd -- --map=reactor --port=24753 --bots=5 \
##     --bot --screenshot=test-output/showcase.png --screenshot-times=6,8,10,12,14,16 --quit-after=17
##
## With `--perf` instead: every player carries only an SMG with endless
## reserve, and the frame rate is sampled for 20 s (`[perf]` line):
##
##   $GODOT --path . -s res://tests/arsenal_showcase.gd -- --perf --map=arena --port=24753 --bots=7 --bot
##
## This launcher names no project class (see tests/arsenal_showcase_run.gd).

func _initialize() -> void:
	change_scene_to_file("res://scenes/arena.tscn")
	_start.call_deferred()

func _start() -> void:
	var perf := OS.get_cmdline_user_args().has("--perf")
	var script := "res://tests/arsenal_perf_run.gd" if perf else "res://tests/arsenal_showcase_run.gd"
	root.add_child((load(script) as GDScript).new())
