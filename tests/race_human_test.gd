extends SceneTree
## Skidline driven by a model human (tests/race_human.gd) through real key
## or pad events, in the real race scene, faster than real time:
##   $GODOT --headless --fixed-fps 60 --path . -s res://tests/race_human_test.gd -- \
##       --host --race-bots=7 --bot-skill=0 --track=greenhill --laps=3 --port=24860 \
##       --human=keys:casual [--human-seed=1] [--human-want=4] [--human-linger=<s>]
## --human=<keys|pad>:<novice|casual|good>. Prints a [human] line (place,
## lap times, drifts, mini-turbos by level, failed drifts, off-road seconds,
## walls, resets, spins, rocket and oil hits) and [human-places]. Exit code
## 1 if the human did not finish, or (with --human-want=N) finished below
## place N.

var _want := 0
var _linger := 0.0

func _initialize() -> void:
	var dev := "keys"
	var lvl := "casual"
	var seed := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--human="):
			var parts := a.substr(8).split(":")
			dev = parts[0]
			if parts.size() > 1:
				lvl = parts[1]
		elif a.begins_with("--human-seed="):
			seed = int(a.substr(13))
		elif a.begins_with("--human-want="):
			_want = int(a.substr(13))
		elif a.begins_with("--human-linger="):
			_linger = float(a.substr(15))
	var driver: Node = load("res://tests/race_human.gd").new()
	driver.setup(dev, lvl, seed)
	driver.set_meta("want", _want)
	driver.set_meta("linger", _linger)
	driver.name = "HumanDriver"
	root.add_child.call_deferred(driver)
	change_scene_to_file.call_deferred("res://scenes/race.tscn")
