extends SceneTree
## How long from pressing Teeterline's start-screen card to the first fun
## moment (your first block landing on your tower), on the real path: the
## games hub, the card press, Teeterline's menu, PLAY (quick play), the game.
## Presses come at once (add your own reading time); the block is left to
## fall on its own, then measured again with DROP held.
##
##   $GODOT --headless --path . -s res://tests/stack_first30_test.gd [-- --drop]
## Prints [stack-first30] lines; exits 1 if the first block lands after 15 s.

const HUB := "res://scenes/games_hub.tscn"
const LIMIT := 15.0

var _quitting := false
## Script and engine errors during the run fail the test.
var _watch = preload("res://tests/stack_error_watch.gd").new()
var _t0 := 0.0
var _stage := 0
var _marks := {}
var _drop := false

func _initialize() -> void:
	OS.add_logger(_watch)
	_drop = "--drop" in OS.get_cmdline_user_args()
	change_scene_to_file(HUB)

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

func _mark(what: String) -> void:
	_marks[what] = _now() - _t0
	print("[stack-first30] %-26s %5.2f s" % [what, _marks[what]])

var _dbg := 0.0

func _process(dt: float) -> bool:
	if _quitting:
		return false
	_dbg += dt
	if _dbg > 45.0:
		print("[stack-first30] FAIL: stuck at stage %d (%s)" % [_stage, current_scene.scene_file_path if current_scene != null else "no scene"])
		_quit(1)
		return false
	var sc := current_scene
	if sc == null:
		return false
	var path := str(sc.scene_file_path)
	match _stage:
		0:
			if path == HUB and sc.get("_cards") != null and (sc.get("_cards") as Dictionary).has("stack"):
				_t0 = _now()
				var b: Button = sc._cards["stack"].button
				b.pressed.emit()
				_mark("card pressed")
				_stage = 1
		1:
			if path.ends_with("stack_menu.tscn") and sc.get("_play") != null and sc.is_node_ready():
				_mark("menu up")
				(sc.get("_play") as Button).pressed.emit()
				_mark("PLAY pressed")
				_stage = 2
		2:
			if path.ends_with("stack.tscn") and sc.get("locals") != null and not (sc.get("locals") as Array).is_empty():
				_mark("game scene up")
				_stage = 3
		3:
			var lv = (sc.get("locals") as Array)[0]
			var t = lv.tower
			if t.active != null and not _marks.has("first block falling"):
				_mark("first block falling")
			if _drop and t.active != null and not _marks.has("drop held"):
				_mark("drop held")
				var e := InputEventKey.new()
				e.keycode = KEY_S
				e.physical_keycode = KEY_S
				e.pressed = true
				Input.parse_input_event(e)
			if t.placed >= 1:
				_mark("first block landed")
				var ok: bool = float(_marks["first block landed"]) <= LIMIT
				print("[stack-first30] %s: card to first landing %.1f s (limit %.0f s), round starts after the warm-up" % ["PASS" if ok else "FAIL", _marks["first block landed"], LIMIT])
				_quit(0 if ok else 1)
				return false
	return false


## Lets the mixer release every stream first (a fast fixed-fps run leaks
## playbacks otherwise), then quits.
func _quit(code := 0) -> void:
	_quitting = true
	var a := root.get_node_or_null("Audio")
	if a != null:
		await a.release_all()
	OS.remove_logger(_watch)
	if _watch.report("[stack-first30]"):
		code = 1
	quit(code)
