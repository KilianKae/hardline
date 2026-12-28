extends Node
## The checks of tests/sound_test.gd (see there).

var _fails := 0

func _ready() -> void:
	await _run()
	print("[sound] %s" % ("OK" if _fails == 0 else "FAIL (%d)" % _fails))
	Audio.quit_game(1 if _fails > 0 else 0)

func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("FAIL: %s" % msg)

func _bus(bus: String) -> float:
	return db_to_linear(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(bus)))

func _press(action: String) -> void:
	for down: bool in [true, false]:
		var e := InputEventAction.new()
		e.action = action
		e.pressed = down
		Input.parse_input_event(e)
		await get_tree().process_frame

func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = true
	return e

func _run() -> void:
	var muted := AudioServer.is_bus_mute(0)
	# Buses follow the settings; a test run's mute is left alone.
	Audio.set_volume("master", 0.5)
	Audio.set_volume("sfx", 0.25)
	Audio.set_volume("music", 0.0)
	_check(is_equal_approx(_bus("Master"), 0.5), "master bus is %f" % _bus("Master"))
	_check(is_equal_approx(_bus("SFX"), 0.25), "effects bus is %f" % _bus("SFX"))
	_check(_bus("Music") < 0.001, "music at 0 is not silent")
	_check(AudioServer.is_bus_mute(0) == muted, "the master mute changed")

	# GamePause puts the sliders right above LEAVE.
	var box := VBoxContainer.new()
	add_child(box)
	var resume := Button.new()
	box.add_child(resume)
	var leave := Button.new()
	box.add_child(leave)
	var gp := GamePause.attach(self, box, func() -> void: pass, {"party_parent": box})
	var sliders: SoundSliders = null
	for c in box.get_children():
		if c is SoundSliders:
			sliders = c
	_check(sliders != null, "GamePause added no sliders")
	_check(box.get_child(-1) == leave and box.get_child(0) == resume, "RESUME / LEAVE moved")
	await get_tree().process_frame
	var master: HSlider = sliders.rows["master"][0]
	_check(is_equal_approx(master.value, 0.5), "the slider does not start at the setting")
	resume.grab_focus()
	await _press("ui_down")
	_check(master.has_focus(), "down from RESUME misses the master slider")
	await _press("ui_left")
	_check(is_equal_approx(Settings.master_volume, 0.45), "left did not lower the master: %f" % Settings.master_volume)
	_check(is_equal_approx(_bus("Master"), 0.45), "the bus did not follow the slider")
	box.hide()
	Audio.set_volume("master", 0.8)
	box.show()
	_check(is_equal_approx(master.value, 0.8), "reopening shows an old value")
	gp.free()
	box.free()

	# The start screen: V opens, arrows set, Esc closes.
	var hub: Control = (load("res://scenes/games_hub.tscn") as PackedScene).instantiate()
	add_child(hub)
	await get_tree().process_frame
	await get_tree().process_frame
	var panel: SoundPanel = hub.get("_sound")
	hub.call("_unhandled_input", _key(KEY_V))
	_check(panel.visible, "V does not open the SOUND panel")
	await _press("ui_left")
	_check(is_equal_approx(Settings.master_volume, 0.75), "the panel's slider is not focused")
	for i in range(8):
		await _press("ui_down")
	_check(panel.is_ancestor_of(get_viewport().gui_get_focus_owner()), "focus left the open panel")
	await _press("ui_cancel")
	_check(not panel.visible, "Esc does not close the SOUND panel")
	for i in range(3):
		await get_tree().process_frame  # its focus call waits two frames
	hub.free()

	# Bluffline's drawn menu.
	var dice := DiceHud.new()
	Audio.set_volume("sfx", 1.0)
	dice._set_volume("sfx", 0.62)
	_check(is_equal_approx(Settings.sfx_volume, 0.6), "Bluffline steps by 5 %%: %f" % Settings.sfx_volume)
	dice._vol_bars["sfx"] = Rect2(100, 0, 200, 8)
	dice._vol_drag = "sfx"
	dice._drag_volume(50.0)
	_check(Settings.sfx_volume == 0.0, "dragging past the end is not 0")
	dice.free()
