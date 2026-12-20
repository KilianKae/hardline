extends Node
## Headless gamepad self-test: feeds joypad (and mouse) events through
## Input.parse_input_event and checks the input map, device switching and
## the intent dictionary PlayerInput builds (dead zones, smooth stick aim,
## keep-last-aim, aim assist, buttons and triggers).
##
##   $GODOT --headless --path . res://tests/pad_selftest.tscn
##
## Prints one line per check and exits with code 1 if any failed.

var _fails := 0
var _checks := 0
var _arena: ArenaStub
var _me: Player

class ArenaStub extends Node:
	var players := {}
	var fx_layer: Node2D

	func all_players() -> Array:
		return players.values()

	func input_blocked() -> bool:
		return false

	func match_running() -> bool:
		return true

	func render_time() -> float:
		return 0.0

func _ready() -> void:
	# Apply parsed events at once (not at the next frame's flush).
	Input.use_accumulated_input = false
	await get_tree().process_frame
	_check_input_map()
	_setup_world()
	await get_tree().process_frame
	await _check_device_switching()
	_check_move_deadzone()
	_check_stick_aim()
	_check_aim_assist()
	await _check_buttons()
	print("[pad-selftest] %d checks, %d failed" % [_checks, _fails])
	preload("res://tests/test_quit.gd").now(get_tree(), 1 if _fails > 0 else 0)

func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("  %s  %s" % ["PASS" if ok else "FAIL", what])

# --- Helpers -------------------------------------------------------------------

func _axis(axis: JoyAxis, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = 0
	ev.axis = axis
	ev.axis_value = value
	Input.parse_input_event(ev)

func _stick(axis_x: JoyAxis, axis_y: JoyAxis, v: Vector2) -> void:
	_axis(axis_x, v.x)
	_axis(axis_y, v.y)

func _button(button: JoyButton, pressed: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = 0
	ev.button_index = button
	ev.pressed = pressed
	ev.pressure = 1.0 if pressed else 0.0
	Input.parse_input_event(ev)

func _read() -> Dictionary:
	return PlayerInput.read(_me, false)

func _aim_deg(intent: Dictionary) -> float:
	return rad_to_deg(((intent.aim as Vector2) - _me.global_position).angle())

func _player(id: int, local: bool, pos: Vector2) -> Player:
	var p := Player.new()
	p.setup(id, "P%d" % id, id, local, _arena)
	_arena.add_child(p)
	p.set_process(false)
	p.set_physics_process(false)
	p.respawn(pos, 1)
	_arena.players[id] = p
	return p

func _setup_world() -> void:
	_arena = ArenaStub.new()
	add_child(_arena)
	_arena.fx_layer = Node2D.new()
	_arena.add_child(_arena.fx_layer)
	_me = _player(1, true, Vector2(500, 500))
	_me.aim = 0.0

# --- Checks ----------------------------------------------------------------------

func _check_input_map() -> void:
	var want := {
		"move_left": "axis", "move_right": "axis", "move_up": "axis", "move_down": "axis",
		"aim_left": "axis", "aim_right": "axis", "aim_up": "axis", "aim_down": "axis",
		"fire": "axis", "grenade": "axis", "dash": "button", "reload": "button",
		"pad_weapon_next": "button", "pad_weapon_prev": "button", "pause": "button",
		"scoreboard": "button", "ui_accept": "button", "ui_cancel": "button",
	}
	for action: String in want:
		var found := false
		if InputMap.has_action(action):
			for ev in InputMap.action_get_events(action):
				if (want[action] == "axis" and ev is InputEventJoypadMotion) or (want[action] == "button" and ev is InputEventJoypadButton):
					found = found or ev.device == -1
		_check(found, "input map: %s has a joypad %s for every pad" % [action, want[action]])
	var dash_buttons := []
	for ev in InputMap.action_get_events("dash"):
		if ev is InputEventJoypadButton:
			dash_buttons.append((ev as InputEventJoypadButton).button_index)
	_check(dash_buttons.has(JOY_BUTTON_A) and dash_buttons.has(JOY_BUTTON_RIGHT_SHOULDER), "input map: dash on A and RB")

func _check_device_switching() -> void:
	Pad.using_pad = false
	_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2(0.9, 0.0))
	await get_tree().process_frame
	_check(Pad.using_pad, "device: right stick switches to pad aim")
	_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2.ZERO)
	var m := InputEventMouseMotion.new()
	m.position = Vector2(300, 300)
	m.relative = Vector2(40, 0)
	Input.parse_input_event(m)
	await get_tree().process_frame
	_check(not Pad.using_pad, "device: moving the mouse switches back to mouse aim")
	var intent := _read()
	_check(intent.aim == _me.get_global_mouse_position(), "device: mouse mode aims at the mouse")
	_button(JOY_BUTTON_X, true)
	_button(JOY_BUTTON_X, false)
	await get_tree().process_frame
	_check(Pad.using_pad, "device: a pad button switches to pad aim")

func _check_move_deadzone() -> void:
	_stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, Vector2(0.2, 0.1))
	_check(_read().move == Vector2.ZERO, "move: left stick inside the 0.25 radial dead zone is ignored")
	_stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, Vector2(0.0, -1.0))
	var mv: Vector2 = _read().move
	_check(mv.distance_to(Vector2(0, -1)) < 0.01, "move: full up gives (0, -1), got %s" % mv)
	_stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, Vector2(0.4, 0.4))
	mv = _read().move
	_check(mv.length() > 0.3 and mv.length() < 0.5 and absf(mv.angle() - PI / 4.0) < 0.01, "move: diagonal keeps its direction, rescaled past the dead zone (%s)" % mv)
	_stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, Vector2.ZERO)

func _check_stick_aim() -> void:
	Pad.using_pad = true
	_me.aim = 0.0
	_read()  # first pad frame adopts the current aim
	_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2(0.2, 0.1))
	_check(absf(_aim_deg(_read())) < 0.01, "aim: right stick inside the dead zone keeps the aim")
	_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2(0.0, 1.0))
	var first := _aim_deg(_read())
	_check(first > 11.0 and first <= 12.01, "aim: turns at most 12 deg per frame (got %.2f)" % first)
	var a := first
	for i in range(10):
		a = _aim_deg(_read())
	_check(absf(a - 90.0) < 0.01, "aim: reaches the stick direction (%.2f)" % a)
	_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2.ZERO)
	a = _aim_deg(_read())
	_check(absf(a - 90.0) < 0.01, "aim: released stick keeps the last aim (%.2f)" % a)
	var d: float = ((_read().aim as Vector2) - _me.global_position).length()
	_check(d >= PlayerInput.AIM_NEAR and d <= PlayerInput.AIM_FAR, "aim: aim point %.0f px out (grenade range)" % d)

func _aim_with_enemy(enemy_deg: float, stick_deg: float, assist: bool, hidden := false) -> float:
	var enemy := _player(2, false, _me.global_position + Vector2.from_angle(deg_to_rad(enemy_deg)) * 300.0)
	enemy.set_host_hidden(hidden)
	Settings.aim_assist = assist
	_me.aim = deg_to_rad(stick_deg)
	PlayerInput._angle = _me.aim
	_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2.from_angle(deg_to_rad(stick_deg)))
	var a := 0.0
	for i in range(30):
		a = _aim_deg(_read())
	_arena.players.erase(2)
	enemy.free()
	_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2.ZERO)
	return a

func _check_aim_assist() -> void:
	var off := _aim_with_enemy(100.0, 94.0, false)
	_check(absf(off - 94.0) < 0.01, "assist off: aim stays on the stick (%.2f)" % off)
	var on := _aim_with_enemy(100.0, 94.0, true)
	_check(on > 94.5 and on < 100.0, "assist on: aim leans toward an enemy 6 deg away (%.2f)" % on)
	var far_off := _aim_with_enemy(130.0, 94.0, true)
	_check(absf(far_off - 94.0) < 0.01, "assist on: enemy outside the 12 deg cone is ignored (%.2f)" % far_off)
	var hidden := _aim_with_enemy(100.0, 94.0, true, true)
	_check(absf(hidden - 94.0) < 0.01, "assist on: enemy hidden by fog is ignored (%.2f)" % hidden)
	# Sticky: turning across an enemy is slower than across empty space.
	var enemy := _player(2, false, _me.global_position + Vector2.from_angle(deg_to_rad(90.0)) * 300.0)
	Settings.aim_assist = true
	PlayerInput._angle = deg_to_rad(90.0)
	_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2.from_angle(deg_to_rad(101.0)))
	var turned := _aim_deg(_read()) - 90.0
	_check(turned < 11.0, "assist on: turn slows while the aim rests on an enemy (%.2f deg/frame)" % turned)
	_arena.players.erase(2)
	enemy.free()
	_stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, Vector2.ZERO)
	Settings.aim_assist = true

## Each press in its own frame (just-pressed lasts for the frame).
func _check_buttons() -> void:
	_button(JOY_BUTTON_A, true)
	_check(bool(_read().dash), "buttons: A dashes")
	_button(JOY_BUTTON_A, false)
	await get_tree().process_frame
	_button(JOY_BUTTON_RIGHT_SHOULDER, true)
	_check(bool(_read().dash), "buttons: RB dashes")
	_button(JOY_BUTTON_RIGHT_SHOULDER, false)
	await get_tree().process_frame
	_button(JOY_BUTTON_X, true)
	_check(bool(_read().reload), "buttons: X reloads")
	_button(JOY_BUTTON_X, false)
	await get_tree().process_frame
	_button(JOY_BUTTON_Y, true)
	_check(int(_read().cycle) == 1, "buttons: Y next weapon")
	_button(JOY_BUTTON_Y, false)
	await get_tree().process_frame
	_button(JOY_BUTTON_LEFT_SHOULDER, true)
	_check(int(_read().cycle) == -1, "buttons: LB previous weapon")
	_button(JOY_BUTTON_LEFT_SHOULDER, false)
	await get_tree().process_frame
	_button(JOY_BUTTON_DPAD_RIGHT, true)
	_check(int(_read().cycle) == 1, "buttons: D-pad right next weapon")
	_button(JOY_BUTTON_DPAD_RIGHT, false)
	await get_tree().process_frame
	_button(JOY_BUTTON_DPAD_LEFT, true)
	_check(int(_read().cycle) == -1, "buttons: D-pad left previous weapon")
	_button(JOY_BUTTON_DPAD_LEFT, false)
	await get_tree().process_frame
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.2)
	_check(not bool(_read().fire), "triggers: a light RT touch does not fire")
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_check(bool(_read().fire), "triggers: RT fires")
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_check(not bool(_read().fire), "triggers: RT released stops firing")
	_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	_check(bool(_read().grenade), "triggers: LT throws a grenade")
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	await get_tree().process_frame
	_button(JOY_BUTTON_START, true)
	_check(Input.is_action_just_pressed("pause"), "buttons: Start pauses")
	_button(JOY_BUTTON_START, false)
	await get_tree().process_frame
	_button(JOY_BUTTON_BACK, true)
	_check(Input.is_action_pressed("scoreboard"), "buttons: Back shows the scoreboard")
	_button(JOY_BUTTON_BACK, false)
	await get_tree().process_frame
	_button(JOY_BUTTON_A, true)
	_check(Input.is_action_pressed("ui_accept"), "menus: A accepts")
	_button(JOY_BUTTON_A, false)
	await get_tree().process_frame
	_button(JOY_BUTTON_B, true)
	_check(Input.is_action_pressed("ui_cancel"), "menus: B goes back")
	_button(JOY_BUTTON_B, false)
	await get_tree().process_frame
