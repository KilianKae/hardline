extends Node
## Drives tests/frontline_leave.gd: Escape, LEAVE TABLE, then checks; twice, so a
## second table must open cleanly after the first was left.

const TABLE := "res://scenes/frontline.tscn"
const MENU := "res://scenes/frontline_menu.tscn"

var _fails := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in range(2):
		if i > 0:
			get_tree().change_scene_to_file(TABLE)
		await _leave_once(i + 1)
	await _cancel_join()
	print("[frontline_leave] %s" % ("ALL PASSED" if _fails == 0 else "FAILED (%d)" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		printerr("[frontline_leave] FAIL: %s" % what)

func _leave_once(n: int) -> void:
	await _wait(0.6)
	var scene := get_tree().current_scene
	_check(scene != null and scene.scene_file_path == TABLE and Net.active(), "table %d did not open" % n)
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.physical_keycode = KEY_ESCAPE
	ev.pressed = true
	Input.parse_input_event(ev)
	await _wait(0.3)
	_check(get_tree().paused, "table %d: Escape did not pause" % n)
	var leave: Button = null
	for b: Button in scene.find_children("*", "Button", true, false):
		if b.text == "LEAVE TABLE" and b.is_visible_in_tree():
			leave = b
	_check(leave != null, "table %d: no LEAVE TABLE button" % n)
	if leave == null:
		return
	leave.pressed.emit()
	await _wait(0.6)
	scene = get_tree().current_scene
	_check(scene != null and scene.scene_file_path == MENU, "table %d: not back at the menu" % n)
	_check(not Net.active(), "table %d: session still open" % n)
	_check(not get_tree().paused, "table %d: tree still paused" % n)

## The menu's CANCEL while a join is still connecting.
func _cancel_join() -> void:
	var menu := get_tree().current_scene
	if menu.scene_file_path != MENU:
		return
	menu.call("_join_address", "127.0.0.1", 24999)
	await _wait(0.1)
	_check(Net.active(), "join did not start")
	(menu.get("_cancel") as Button).pressed.emit()
	await _wait(0.1)
	_check(not Net.active() and not bool(menu.get("_busy")), "CANCEL did not stop the join")

func _wait(s: float) -> void:
	await get_tree().create_timer(s, true).timeout
