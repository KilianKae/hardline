extends Node
## The checks of tests/start_screen_test.gd (see there).

var failures: Array[String] = []
var notes: Array[String] = []

func _ready() -> void:
	_run()

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _press(action: String) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	Input.parse_input_event(e)
	await get_tree().process_frame
	var r := InputEventAction.new()
	r.action = action
	r.pressed = false
	Input.parse_input_event(r)
	await get_tree().process_frame
	await get_tree().process_frame

func _focus() -> Control:
	return get_viewport().gui_get_focus_owner()

func _run() -> void:
	await _wait(0.6)
	var hub := get_tree().current_scene
	var cards: Dictionary = hub.get("_cards")
	for g: Dictionary in Games.LIST:
		if not cards.has(str(g.id)):
			failures.append("no card for %s" % g.id)
	if not (_focus() is Button):
		failures.append("nothing focused at start")
	# Snake through the grid from the first card: every card must take focus.
	(cards[str(Games.LIST[0].id)].button as Button).grab_focus()
	await get_tree().process_frame
	var seen := {}
	var panel_seen := false
	var buttons := {}
	for id: String in cards:
		buttons[cards[id].button] = id
	for pass_dir: String in ["ui_right", "ui_down", "ui_left", "ui_down", "ui_right", "ui_down", "ui_left"]:
		for k in range(6):
			var f := _focus()
			if buttons.has(f):
				seen[buttons[f]] = true
			elif f != null and hub.get("_solo_box").is_ancestor_of(f):
				panel_seen = true
			await _press(pass_dir)
	var f2 := _focus()
	if buttons.has(f2):
		seen[buttons[f2]] = true
	for id: String in cards:
		if not seen.has(id):
			failures.append("card %s never focused by arrows" % id)
	if not panel_seen:
		failures.append("arrows never reach the PARTY panel")
	notes.append("%d/%d cards and the party panel reached by arrows" % [seen.size(), cards.size()])
	# Party: start one, the panel switches.
	var party := Party.get_party()
	party.host(false)
	await _wait(0.3)
	if not (hub.get("_party_box") as Control).visible or not (hub.get("_start_btn") as Control).visible:
		failures.append("party panel not shown after hosting")
	await _press("ui_accept")  # pick the focused card
	await _wait(0.2)
	if party.pick == "":
		failures.append("Enter on a card did not pick it in a party")
	else:
		notes.append("party pick by Enter: %s" % party.pick)
	party.leave()
	await _wait(0.3)
	# Alone: Enter opens the focused card's menu.
	var target: Button = cards["race"].button if cards.has("race") else cards.values()[0].button
	target.grab_focus()
	await get_tree().process_frame
	var want := str(Games.by_id(buttons[target]).menu)
	await _press("ui_accept")
	await _wait(1.0)
	var now := get_tree().current_scene.scene_file_path
	if now != want:
		failures.append("Enter opened %s, not %s" % [now, want])
	else:
		notes.append("Enter opens %s" % want.get_file())
	# A game menu's "back" goes to main.tscn: that lands on the start screen.
	Settings.last_game = "shooter"
	get_tree().change_scene_to_file("res://scenes/main.tscn")
	await _wait(1.0)
	now = get_tree().current_scene.scene_file_path
	if now != Games.START:
		failures.append("back from a game menu landed on %s" % now)
	else:
		notes.append("back from a game menu: start screen")
	# The HARDLINE card opens the shooter's own menu, which stays.
	var hub2 := get_tree().current_scene
	var shooter: Button = (hub2.get("_cards") as Dictionary)["shooter"].button
	shooter.grab_focus()
	await get_tree().process_frame
	await _press("ui_accept")
	await _wait(1.2)
	now = get_tree().current_scene.scene_file_path
	if now != "res://scenes/main.tscn":
		failures.append("HARDLINE opened %s" % now)
	else:
		notes.append("HARDLINE opens its menu")
	print("[start] cards=%d passed=%s failed=%d %s | %s" % [cards.size(), str(failures.is_empty()), failures.size(),
		"; ".join(failures), "; ".join(notes)])
	get_tree().quit(0 if failures.is_empty() else 1)
