extends SceneTree
## Slapline's COUCH GAME page driven by real input events, windowed, with
## screenshots (no shortcuts: the same key and pad events a player makes):
##   $GODOT --path . --resolution 1600x900 -s res://tests/slap_couch_look.gd -- --port=24844
## Z sits P1 down, M P2, pad 0's A P3; Z again stands P1 up; Backspace clears
## the table; then Z, M and pad A sit down again and START COUCH GAME is
## pressed with Enter. Saves test-output/slap_couch_<n>.png and checks that
## the game opens with three local players (exit 1 if not).

var _f := 0
var _menu: Node
var _shots := 0
var _fail := ""

func _initialize() -> void:
	change_scene_to_file("res://scenes/slap_menu.tscn")

func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	Input.parse_input_event(e)
	var r := e.duplicate() as InputEventKey
	r.pressed = false
	Input.parse_input_event(r)

func _pad_a(dev: int) -> void:
	var b := InputEventJoypadButton.new()
	b.device = dev
	b.button_index = JOY_BUTTON_A
	b.pressed = true
	Input.parse_input_event(b)
	var r := b.duplicate() as InputEventJoypadButton
	r.pressed = false
	Input.parse_input_event(r)

func _shot() -> void:
	_shots += 1
	var path := "res://test-output/slap_couch_%d.png" % _shots
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://test-output"))
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(path))
	print("[slap-couch] saved ", path)

func _process(_d: float) -> bool:
	_f += 1
	match _f:
		30:
			_menu = current_scene
			_menu.call("_open_page", "couch")
		40: _key(KEY_Z)
		50: _key(KEY_M)
		60: _pad_a(0)
		75: _shot()  # three seated
		85: _key(KEY_Z)  # P1 stands up
		100: _shot()
		110: _key(KEY_BACKSPACE)
		125: _shot()  # empty again
		135: _key(KEY_Z)
		145: _key(KEY_M)
		155: _pad_a(0)
		170: _shot()
		180:
			# START COUCH GAME, the way a player gets there: focus it, press Enter.
			var start: Button = _menu.get("_couch_start")
			if start == null:
				_fail = "no START COUCH GAME button"
			else:
				start.grab_focus()
		185: _key(KEY_ENTER)
		420:
			_shot()  # the table, three keycaps
			var g := current_scene
			if g == null or str(g.name) != "Slapline":
				_fail = "the game did not open (scene %s)" % (str(g.name) if g != null else "none")
			elif (g.get("locals") as Array).size() != 3:
				_fail = "%d local players, wanted 3" % (g.get("locals") as Array).size()
		430:
			if _fail != "":
				print("[slap-couch] FAIL: ", _fail)
			else:
				print("[slap-couch] passed: 3 couch players seated by key and pad")
			preload("res://tests/test_quit.gd").now(self, 1 if _fail != "" else 0)
	return false
