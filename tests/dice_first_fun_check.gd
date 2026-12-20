extends Node
## The steps of tests/dice_first_fun_test.gd (see there).

const REACT := 0.8  # seconds a person takes to see a screen and press

func _ready() -> void:
	_run()

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _accept() -> void:
	for down in [true, false]:
		var e := InputEventAction.new()
		e.action = "ui_accept"
		e.pressed = down
		Input.parse_input_event(e)
		await get_tree().process_frame

func _run() -> void:
	SkillLadder.reset_for_tests()
	await _wait(1.0)
	var hub := get_tree().current_scene
	var cards: Dictionary = hub.get("_cards")
	(cards["dice"].button as Button).grab_focus()
	await _wait(REACT)
	var t0 := Time.get_ticks_msec()
	await _accept()
	# The Bluffline menu: QUICK GAME has the focus.
	while get_tree().current_scene == null or not get_tree().current_scene.scene_file_path.ends_with("dice_menu.tscn"):
		await get_tree().process_frame
	var t_menu := Time.get_ticks_msec()
	await _wait(REACT)
	await _accept()
	var t_quick := Time.get_ticks_msec()
	print("[first-fun] card pressed; menu up %.1f s later; QUICK GAME pressed %.1f s after the card" % [
		(t_menu - t0) / 1000.0, (t_quick - t0) / 1000.0])
	while get_tree().current_scene == null or not get_tree().current_scene.scene_file_path.ends_with("dice.tscn"):
		await get_tree().process_frame
	var game := get_tree().current_scene
	var deadline := Time.get_ticks_msec() + 60000
	while int(game.get("_reveals_seen")) == 0 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	print("[first-fun] first reveal %.1f s after the card" % ((Time.get_ticks_msec() - t0) / 1000.0))
	await _wait(0.5)
	preload("res://tests/test_quit.gd").now(get_tree(), 0)
