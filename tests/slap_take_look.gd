extends SceneTree
## The slap-result line, caught on purpose: plays a game against bots
## (--bot) and screenshots 0.15 s and 0.6 s after each of the first three
## takes, while the callout ("PAIR!", "X takes 5 · in 0.69 s") is up.
##   $GODOT --path . --resolution 1600x900 --disable-vsync --max-fps 60 -s res://tests/slap_take_look.gd -- --bot --slap-bots=3 --port=24846
## Saves test-output/slap_take_<n>_<a|b>.png.
## --near: only takes you lost by a hair ("you: N ms behind"); try hard bots
## for close races: -- --bot --slap-bots=3 --slap-skill=2 --port=24846 --near
## (stops after one; saves slap_near_1_<a|b>.png; exit 1 if none comes in 4 minutes).
## --hands: instead, three shots while a slap hand pulls back over its seat
## (plates and counts must stay on top): slap_hands_<n>.png.

var _takes := 0
var _since := -1.0
var _shots := 0
var _last_sub := ""

var _near := false
var _hands := false
var _hand_shots := 0
var _hand_wait := 0.0
var _waited := 0.0

func _initialize() -> void:
	_near = "--near" in OS.get_cmdline_user_args()
	_hands = "--hands" in OS.get_cmdline_user_args()
	change_scene_to_file("res://scenes/slap.tscn")

func _process(delta: float) -> bool:
	if preload("res://tests/test_quit.gd").going():
		return false
	var sc := current_scene
	if sc == null or sc.get("hud") == null:
		return false
	if _hands:
		_hand_wait -= delta
		var table: Node = sc.get("table")
		for h: Dictionary in table.get("hands"):
			var back := float(h.t) - float(h.hold)
			if back > 0.04 and back < 0.09 and _hand_wait <= 0.0:
				_hand_shots += 1
				_hand_wait = 1.5
				root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://test-output/slap_hands_%d.png" % _hand_shots))
				print("[slap-take] hand pulling back from seat %d: slap_hands_%d.png" % [int(h.seat), _hand_shots])
				break
		if _hand_shots >= 3:
			preload("res://tests/test_quit.gd").now(self, 0)
		return false
	var big: Dictionary = sc.get("hud").get("_big")
	var sub := str(big.get("sub", ""))
	_waited += delta
	if _near and _waited > 240.0:
		print("[slap-take] FAIL: no near miss in 4 minutes")
		preload("res://tests/test_quit.gd").now(self, 1)
		return false
	var wanted := sub.contains(" behind") if _near else (sub.contains(" takes ") or sub.contains("You take "))
	if sub != _last_sub and wanted:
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
				root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://test-output/slap_%s_%d_%s.png" % ["near" if _near else "take", _takes, tag]))
				print("[slap-take] take %d +%.2f s: %s" % [_takes, at, sub])
	if _shots >= (2 if _near else 6):
		preload("res://tests/test_quit.gd").now(self, 0)
	return false
