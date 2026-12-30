extends SceneTree
## Shows the campaign's screens between battles without a server, from a made-up FR_WAR, and
## saves pictures of them (jpg):
##   tools/godot_quiet.sh --path . --resolution 1600x900 -s res://tests/frontline_screens.gd \
##     -- --bot --shots=map,market --heroes=1,4 --act=0 --out=/abs/dir/name
## --shots: camp, foe, road, travel, act, look, rest, parted, market, event, shrine, deck, drop, spoils
## (default all). --headless with no --out runs through them all and only checks that nothing breaks:
## every spot lies on the screen, none covers another, and keys and pad reach what they should.
## --perf prints the script time of a frame of each screen (needs a window).

func _initialize() -> void:
	_start.call_deferred()

func _start() -> void:
	var driver := load("res://tests/frontline_screens_driver.gd") as GDScript
	if driver == null or not driver.can_instantiate():
		quit(1)
		return
	root.add_child(driver.new())
