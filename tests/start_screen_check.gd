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

## Every card's text inside the card: the blurb in at most three lines, no
## word alone on its last line, the WIN line above the card's bottom edge.
func _check_blurbs(hub: Node, cards: Dictionary) -> void:
	var lines := {}
	for g: Dictionary in Games.LIST:
		var b: Button = cards[str(g.id)].button
		var bottom := b.get_global_rect().end.y - 6.0
		for n in b.find_children("*", "Label", true, false):
			var l := n as Label
			if not l.is_visible_in_tree():
				continue
			if l.text == str(g.blurb):
				var c := l.get_line_count()
				lines[c] = int(lines.get(c, 0)) + 1
				if c > 3:
					failures.append("%s blurb wraps to %d lines" % [g.id, c])
				elif c > 1 and _last_line_words(l) == 1:
					failures.append("%s blurb leaves one word on its last line" % g.id)
			if l.get_global_rect().end.y > bottom + 0.5 and l.text.strip_edges() != "":
				failures.append("%s: '%s' runs past the card's bottom" % [g.id, l.text.left(20)])
			if l.clip_text and l.text.strip_edges() != "":
				var tw := l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x
				if tw > l.size.x + 0.5:
					failures.append("%s: '%s' is cut (%d px in %d)" % [g.id, l.text, tw, l.size.x])
		# The chips sit under the picture, not on it (they covered what a game drew there).
		var pic: Control = cards[str(g.id)].preview
		for k: String in ["bots", "tag", "wants"]:
			var chip: Control = cards[str(g.id)][k]
			if chip.is_visible_in_tree() and chip.get_global_rect().intersects(pic.get_global_rect()):
				failures.append("%s: the %s chip covers the picture" % [g.id, k])
	notes.append("blurb lines (lines: cards): %s" % str(lines))

## The PARTY panel: alone it ends where its content does (no empty band),
## and with the join list full it still leaves the key hints on screen.
func _check_panel(hub: Node) -> void:
	var panel: Control = hub.get("_panel")
	var hints: Label = hub.get("_hints")
	var screen := get_viewport().get_visible_rect().size.y
	for crowd in [0, 6]:
		for i in range(crowd):
			Lan.games["fit-%d" % i] = {"name": "Host%d" % i, "mode": "party" if i < 4 else "ffa", "map": "Skidline",
				"players": 2, "max": 8, "address": "192.168.1.%d" % (40 + i), "port": 24600 + i,
				"protocol": Proto.PROTOCOL, "seen": Net.now() + 600.0}
		hub.call("_sync_join")
		await _wait(0.3)
		var last := 0.0
		for n in panel.find_children("*", "Control", true, false):
			var c := n as Control
			if c.is_visible_in_tree() and not (c is Container):
				last = maxf(last, c.get_global_rect().end.y)
		var band := panel.get_global_rect().end.y - last
		if band > 30.0:
			failures.append("party panel (%d nearby): %d px empty at its bottom" % [crowd, band])
		if hints.get_global_rect().end.y > screen + 0.5:
			failures.append("party panel (%d nearby): the key hints run off the screen (%d > %d)" % [crowd, hints.get_global_rect().end.y, screen])
		if panel.get_global_rect().end.y > hints.get_global_rect().position.y:
			failures.append("party panel (%d nearby) runs into the key hints" % crowd)
		notes.append("panel %d nearby: %d px tall, how-to %s" % [crowd, panel.size.y,
			"shown" if (hub.get("_how_box") as Control).visible else "hidden"])
		for i in range(crowd):
			Lan.games.erase("fit-%d" % i)
	hub.call("_sync_join")

## Words on a wrapped label's last line (by re-wrapping its text at its width).
func _last_line_words(l: Label) -> int:
	var f := l.get_theme_font("font")
	var fs := l.get_theme_font_size("font_size")
	var words := l.text.split(" ", false)
	var line := ""
	var count := 0
	for w in words:
		var t := w if line == "" else line + " " + w
		if f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > l.size.x and line != "":
			line = w
			count = 1
		else:
			line = t
			count += 1
	return count

func _key(code: Key, unicode := 0) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.unicode = unicode if down else 0
		e.pressed = down
		Input.parse_input_event(e)
		await get_tree().process_frame
	await get_tree().process_frame

## The name prompt: not shown in automated runs, N opens it, the pad path
## (pick a ready name, PLAY AS) renames, typing from a button lands in the
## box, Esc keeps the name, the cards get no input meanwhile.
func _check_name(hub: Node, shots: String) -> void:
	var p: NamePrompt = hub.get("_name_prompt")
	var forced := OS.get_cmdline_user_args().has("--name-prompt")
	if p == null:
		failures.append("no name prompt")
		return
	if p.visible != forced:
		failures.append("name prompt shown=%s at launch (automated, --name-prompt=%s)" % [p.visible, forced])
	if forced and shots != "":
		await _wait(0.4)
		_shot(shots + "_name.png")
	if p.visible:
		await _press("ui_cancel")
	var before := Settings.player_name
	# N opens it as a rename; focus stays inside; Esc keeps the name.
	Pad.using_pad = false
	await _key(KEY_N, 0)
	await _wait(0.2)
	if not p.visible:
		failures.append("N does not open the name prompt")
	elif not p.edit.has_focus():
		failures.append("keyboard rename: the text box is not focused")
	await _press("ui_right")
	await _press("ui_down")
	if _focus() == null or not p.is_ancestor_of(_focus()):
		failures.append("arrows leave the name prompt while it is open (focus: %s)" % _focus())
	await _press("ui_cancel")
	if p.visible or Settings.player_name != before:
		failures.append("Esc: prompt visible=%s, name %s -> %s" % [p.visible, before, Settings.player_name])
	if not (_focus() is Button) or p.is_ancestor_of(_focus()):
		failures.append("Esc from the name prompt leaves no card focused")
	# Pad: A on the first ready name, then A on PLAY AS.
	Pad.using_pad = true
	hub.call("_open_name", true)
	await _wait(0.2)
	if _focus() != p.pick_buttons[0]:
		failures.append("pad: the first ready name is not focused (focus: %s)" % _focus())
	var pick := p.pick_buttons[0].text
	await _press("ui_accept")
	if _focus() != p.play_button or not p.play_button.text.contains(pick.to_upper()):
		failures.append("pad: after picking %s, focus %s, button '%s'" % [pick, _focus(), p.play_button.text])
	await _press("ui_accept")
	await _wait(0.1)
	if p.visible or Settings.player_name != pick or str(hub.get("_name_edit").text) != pick:
		failures.append("pad rename to %s: visible=%s, name=%s" % [pick, p.visible, Settings.player_name])
	# Typing on a focused button goes into the box.
	hub.call("_open_name", false)
	await _wait(0.2)
	p.edit.text = ""
	p.pick_buttons[1].grab_focus()
	await get_tree().process_frame
	for ch in "Mia":
		await _key(OS.find_keycode_from_string(ch.to_upper()), ch.unicode_at(0))
	if p.edit.text != "Mia":
		failures.append("typing from a button: box reads '%s'" % p.edit.text)
	await _key(KEY_ENTER, 0)
	await _wait(0.1)
	if Settings.player_name != "Mia":
		failures.append("typed rename: name is %s" % Settings.player_name)
	Pad.using_pad = false
	notes.append("name prompt: N, pad pick (%s), typed (Mia), Esc ok" % pick)
	Settings.player_name = before
	hub.get("_name_edit").text = before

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
	# Headless windows open 1280x1280: lay out as on a 16:9 screen.
	if DisplayServer.get_name() == "headless":
		get_tree().root.size = Vector2i(1280, 720)
	await _wait(0.6)
	var hub := get_tree().current_scene
	var shots := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--start-shots="):
			shots = arg.get_slice("=", 1)
	if not (_focus() is Button) and not (OS.get_cmdline_user_args().has("--name-prompt") and _focus() is LineEdit):
		failures.append("nothing focused at start")
	if shots != "" and not OS.get_cmdline_user_args().has("--name-prompt"):
		await _shots(hub, shots)
	var cards: Dictionary = hub.get("_cards")
	for g: Dictionary in Games.LIST:
		if not cards.has(str(g.id)):
			failures.append("no card for %s" % g.id)
	await _check_blurbs(hub, cards)
	await _check_panel(hub)
	await _check_name(hub, shots)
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
		var pc: Dictionary = cards[party.pick]
		if not (pc.tag as Control).is_visible_in_tree():
			failures.append("the picked card shows no YOUR PICK chip")
		elif (pc.tag as Control).get_global_rect().intersects((pc.preview as Control).get_global_rect()):
			failures.append("the YOUR PICK chip covers the picture")
		if shots != "":
			await _wait(0.4)
			_shot(shots + "_party.png")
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
	await Audio.release_all()
	get_tree().quit(code)
