extends SceneTree
## What a newcomer sees after slapping at the wrong moment, windowed: opens
## the game against bots and presses Space (a real key event) every few
## seconds, whatever the pile shows, then screenshots the callout:
##   $GODOT --path . --resolution 1280x720 -s res://tests/slap_wrong_look.gd -- --slap-bots=2 --port=24846
## Saves test-output/slap_wrong_<n>.png.

var _f := 0
var _n := 0

func _initialize() -> void:
	change_scene_to_file("res://scenes/slap.tscn")

func _process(_d: float) -> bool:
	_f += 1
	# Deal starts ~5 s in at 60 fps; press every 2.5 s after that.
	if _f > 420 and (_f - 420) % 150 == 0:
		var e := InputEventKey.new()
		e.keycode = KEY_SPACE
		e.physical_keycode = KEY_SPACE
		e.pressed = true
		Input.parse_input_event(e)
		var r := e.duplicate() as InputEventKey
		r.pressed = false
		Input.parse_input_event(r)
	if _f > 420 and (_f - 420) % 150 == 22:
		_n += 1
		var path := ProjectSettings.globalize_path("res://test-output/slap_wrong_%d.png" % _n)
		root.get_texture().get_image().save_png(path)
	if _n >= 8:
		preload("res://tests/test_quit.gd").now(self, 0)
	return false
