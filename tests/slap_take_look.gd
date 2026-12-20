extends SceneTree
## The slap-result line, caught on purpose: plays a game against bots
## (--bot) and screenshots 0.15 s and 0.6 s after each of the first three
## takes, while the callout ("PAIR!", "X takes 5 · in 0.69 s") is up.
##   $GODOT --path . --resolution 1600x900 --disable-vsync --max-fps 60 -s res://tests/slap_take_look.gd -- --bot --slap-bots=3 --port=24846
## Saves test-output/slap_take_<n>_<a|b>.png.

var _takes := 0
var _since := -1.0
var _shots := 0
var _last_sub := ""

func _initialize() -> void:
	change_scene_to_file("res://scenes/slap.tscn")

func _process(delta: float) -> bool:
	var sc := current_scene
	if sc == null or sc.get("hud") == null:
		return false
	var big: Dictionary = sc.get("hud").get("_big")
	var sub := str(big.get("sub", ""))
	if sub != _last_sub and (sub.contains(" takes ") or sub.contains("You take ")):
		_takes += 1
		_since = 0.0
	_last_sub = sub
	if _since >= 0.0:
		var before := _since
		_since += delta
		for at: float in [0.15, 0.6]:
			if before < at and _since >= at:
				_shots += 1
				var tag := "a" if at < 0.3 else "b"
				root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://test-output/slap_take_%d_%s.png" % [_takes, tag]))
				print("[slap-take] take %d +%.2f s: %s" % [_takes, at, sub])
	if _shots >= 6:
		quit(0)
	return false
