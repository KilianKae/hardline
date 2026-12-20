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

## Windowed: screenshots while a pad walks the grid (first card, two rows
## down, the last card, then right into the PARTY panel).
func _shots(hub: Node, prefix: String) -> void:
	var cards: Dictionary = hub.get("_cards")
	# Two fake neighbours: a party and a plain game host (not a party).
	Lan.games["shot-party"] = {"name": "Mia", "mode": "party", "map": "Skidline", "players": 3, "max": 8,
		"address": "192.168.1.20", "port": 24600, "protocol": Proto.PROTOCOL, "seen": Net.now() + 600.0}
	Lan.games["shot-game"] = {"name": "Player933", "mode": "ffa", "map": "arena", "players": 1, "max": 8,
		"address": "192.168.1.21", "port": 24601, "protocol": Proto.PROTOCOL, "seen": Net.now() + 600.0}
	hub.call("_sync_join")
	(cards[str(Games.LIST[0].id)].button as Button).grab_focus()
	await _wait(1.0)
	_shot(prefix + "_top.png")
	for k in range(2):
		await _press("ui_down")
	await _wait(0.6)
	_shot(prefix + "_mid.png")
	(cards[str(Games.LIST[-1].id)].button as Button).grab_focus()
	await _wait(0.8)
	_shot(prefix + "_end.png")
	for k in range(3):
		await _press("ui_right")
	await _wait(0.5)
	_shot(prefix + "_panel.png")
	Lan.games.erase("shot-party")
	Lan.games.erase("shot-game")

func _shot(path: String) -> void:
	get_viewport().get_texture().get_image().save_png(path)
	print("[start] screenshot %s (focus: %s)" % [path, _focus()])

func _focus() -> Control:
	return get_viewport().gui_get_focus_owner()

func _run() -> void:
	# Own ports unless given (beside tests/party_test.gd: 25410-25439).
	var args := " ".join(OS.get_cmdline_user_args())
	if not args.contains("--port="):
		Settings.port = 25450
	if not args.contains("--discovery-port="):
		Lan.listen(false)
		Settings.discovery_port = 25459
		Lan.listen(true)
	await _wait(0.6)
	var hub := get_tree().current_scene
	var shots := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--start-shots="):
			shots = arg.get_slice("=", 1)
	if not (_focus() is Button):
		failures.append("nothing focused at start")
	if shots != "":
		await _shots(hub, shots)
	var cards: Dictionary = hub.get("_cards")
	for g: Dictionary in Games.LIST:
		if not cards.has(str(g.id)):
			failures.append("no card for %s" % g.id)
	# Every card reachable from the first one with arrows alone (a search
	# over the focus graph: from each card, each of the four directions).
	var buttons := {}
	for id: String in cards:
		buttons[cards[id].button] = id
	var seen := {}
	var panel_seen := false
	var queue: Array = [cards[str(Games.LIST[0].id)].button]
	seen[buttons[queue[0]]] = true
	while not queue.is_empty():
		var from: Button = queue.pop_front()
		for dir: String in ["ui_right", "ui_down", "ui_left", "ui_up"]:
			from.grab_focus()
			await get_tree().process_frame
			await _press(dir)
			var f := _focus()
			if buttons.has(f) and not seen.has(buttons[f]):
				seen[buttons[f]] = true
				queue.append(f)
			elif f != null and hub.get("_solo_box").is_ancestor_of(f):
				panel_seen = true
	for id: String in cards:
		if not seen.has(id):
			failures.append("card %s never focused by arrows" % id)
	if not panel_seen:
		failures.append("arrows never reach the PARTY panel")
	# And back: from the panel, left lands on a card.
	var first_panel := hub.call("_first_button", hub.get("_solo_box")) as Button
	if first_panel != null:
		first_panel.grab_focus()
		await get_tree().process_frame
		await _press("ui_left")
		if not buttons.has(_focus()):
			failures.append("left from the PARTY panel does not reach a card")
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
	# The last card: far down, so coming back must scroll to it too.
	var back_id := str(Games.LIST[-1].id)
	var target: Button = cards[back_id].button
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
	# The menu's own "◂  ALL GAMES": the start screen, on that game's card.
	var back_btn: Button = null
	for n in get_tree().current_scene.find_children("*", "Button", true, false):
		if (n as Button).text.contains("ALL GAMES"):
			back_btn = n
	if back_btn == null:
		failures.append("%s has no ◂  ALL GAMES button" % want.get_file())
	else:
		back_btn.pressed.emit()
	await _wait(1.0)
	now = get_tree().current_scene.scene_file_path
	var back_hub := get_tree().current_scene
	var back_cards: Dictionary = back_hub.get("_cards") if now == Games.START else {}
	if now != Games.START:
		failures.append("back from a game menu landed on %s" % now)
	elif not back_cards.has(back_id) or _focus() != back_cards[back_id].button:
		failures.append("back from %s focused %s, not its card" % [back_id, _focus()])
	else:
		notes.append("back from a game menu: start screen, on the %s card" % back_id)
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
	_quit_clean(0 if failures.is_empty() else 1)

## Quits once the music has let go of its stream (a quit while a loop plays
## leaves menu_loop.wav "still in use at exit", as Audio.quit_game explains).
func _quit_clean(code: int) -> void:
	Audio.stop_music(0.0)
	await get_tree().create_timer(0.2, true, false, true).timeout
	get_tree().quit(code)
