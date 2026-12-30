extends Node
## See frontline_lesson.gd.

const MENU := "res://scenes/frontline_menu.tscn"
const LIMIT := 90.0
const Phase := FrontServer.Phase

var _fails := 0
var _t := 0.0

func _ready() -> void:
	_run.call_deferred()

func _process(delta: float) -> void:
	_t += delta
	if _t > LIMIT:
		_check(false, "timed out")
		_finish()

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		printerr("[frontline_lesson] FAIL: %s" % what)

func _finish() -> void:
	print("[frontline_lesson] %s, %.0f s" % ["ALL PASSED" if _fails == 0 else "%d FAILURES" % _fails, _t])
	get_tree().quit(1 if _fails > 0 else 0)

func _until(what: Callable) -> void:
	while not what.call():
		await get_tree().process_frame

func _in_menu() -> bool:
	var s := get_tree().current_scene
	return s != null and s.scene_file_path == MENU and s.is_node_ready()

func _on_table() -> bool:
	var s := get_tree().current_scene
	return s != null and s.has_method("lesson_page") and s.server != null and s.my_seat >= 0

func _wait_page(game: Node, title: String) -> void:
	await _until(func() -> bool: return not (game.lesson_page() as Dictionary).is_empty())
	_check(game.lesson_page().title == title, "expected the page '%s', got '%s'" % [title, game.lesson_page().title])

func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	get_viewport().push_input(e)

func _mine(game: Node) -> int:
	return int(game.seat_state(0).power)

func _theirs(game: Node) -> int:
	return int(game.seat_state(1).power)

## Round 1 by the book, trying other moves on the way.
func _first_round(game: Node) -> void:
	await _wait_page(game, "Welcome to Frontline")
	_check(game.seat_name(1) == FrontLesson.RIVAL and Array(game.hand) == Array(FrontLesson.HAND), "the trainer and the dealt hand")
	_check(_theirs(game) == 4, "the trainer opens with 4 Power, not %d" % _theirs(game))
	_check(not game.can_swap(), "no swapping in the tutorial")
	var plays: int = game.server.stats.plays
	game.click_hand_card(game.hand.find(FrontLesson.FIRST))
	game.action_pass()
	_check(game.server.stats.plays == plays and game.can_act(), "nothing can be played before the page is read")
	_key(KEY_SPACE)
	await _wait_page(game, "Play your first card")
	game.click_hand_card(0)
	game.begin_drag(0)
	game.action_pass()
	_check(game.can_act() and not game.aiming and game.hand.size() == 8, "only the Sun Knight can be played")
	game.click_hand_card(game.hand.find(FrontLesson.FIRST))
	await _wait_page(game, "You take turns")
	_check(_mine(game) == 6 and _theirs(game) == 10, "6 to 10 after two cards, not %d to %d" % [_mine(game), _theirs(game)])
	_key(KEY_SPACE)
	await _wait_page(game, "Now strike")
	game.click_hand_card(game.hand.find(FrontLesson.SECOND))
	_check(game.aiming and game.aim_opts.size() == 3, "the Pyromancer picks one of three")
	game.cancel_aim()
	_check(game.lesson_page().title == "Now strike", "taking the aim back keeps the page")
	game.click_hand_card(game.hand.find(FrontLesson.SECOND))
	game.fire_aim(randi() % 3)
	await _wait_page(game, "Know when to stop")
	_check(_mine(game) == 11 and _theirs(game) == 7 and bool(game.seat_state(1).passed), "11 to 7 and the trainer has passed")
	game.click_hand_card(0)
	_check(not game.aiming and game.can_act(), "no card where a pass is due")
	game.action_pass()
	await _until(func() -> bool: return game.phase == Phase.ROUND_END and not game.is_playing_back())
	_check(int(game.seat_state(0).crowns) == 1, "round 1 is won")
	game.send_ready()
	await _until(func() -> bool: return game.choice.is_open())
	_check(Array(game.choice.cards) == Array(FrontLesson.DRAFT), "the draft is dealt too")
	game.choice.confirm(0)
	await _wait_page(game, "One hand for all rounds")
	_check(game.hand.size() in [8, 9], "8 or 9 cards in round 2, not %d" % game.hand.size())
	_key(KEY_SPACE)
	_check(game.lesson_page().is_empty(), "round 2 is the player's own")

func _decide(srv: FrontServer, seat: int) -> void:
	srv.sim._next_token_iid += 1
	srv.sim._spawn_unit(srv.sim.seats[seat], 1, FrontSim.CardInst.new(srv.sim._next_token_iid, FrontCards.C_TROOPER_TOKEN, seat, true), 99, true, false, [])
	while srv.phase == Phase.PLAY:
		srv._apply_action(srv.sim.turn_seat, -1, 0, -1, -1)

func _run() -> void:
	await _until(_in_menu)
	var menu := get_tree().current_scene
	_check(menu._lesson.note != "", "a beginner is pointed at the tutorial")
	menu._lesson.pressed.emit()
	await _until(_on_table)
	var game := get_tree().current_scene
	await _first_round(game)

	# Lose the next two: the last round has its page, and the match starts again from the top.
	_decide(game.server, 1)
	await _until(func() -> bool: return game.phase == Phase.ROUND_END and not game.is_playing_back())
	game.send_ready()
	await _until(func() -> bool: return game.choice.is_open())
	game.choice.confirm(1)
	await _wait_page(game, "The last round")
	_key(KEY_SPACE)
	_decide(game.server, 1)
	await _until(func() -> bool: return game.phase == Phase.ROUND_END and not game.is_playing_back())
	game.send_ready()
	await _until(func() -> bool: return game.phase == Phase.RESULTS)
	_check(not FrontConfig.lesson_done, "a lost tutorial is not done")
	game.send_ready()

	await _until(func() -> bool: return game.server.match_no == 2)
	await _first_round(game)
	# The rest as a careless player would: any card, until the trainer is beaten or not.
	game._auto = FrontBot.new(2)
	await _until(func() -> bool: return game.phase == Phase.ROUND_END and not game.is_playing_back())
	game._auto = null
	if not game.server.sim.match_over:
		game.send_ready()
		await _until(func() -> bool: return game.choice.is_open())
		game.choice.confirm(1)
		await _wait_page(game, "The last round")
		_key(KEY_SPACE)
		_decide(game.server, 0)
		await _until(func() -> bool: return game.phase == Phase.ROUND_END and not game.is_playing_back())
	game.send_ready()
	await _until(func() -> bool: return game.phase == Phase.RESULTS)
	_check(FrontConfig.lesson_done, "won once, it is done")
	_check(FrontConfig.matches_won == 0 and FrontConfig.rounds_won == 0, "the tutorial is not in the records")
	game.send_ready()
	await _until(_in_menu)
	menu = get_tree().current_scene
	_check(not FrontConfig.lesson and menu._lesson.note == "", "back in the menu, nothing points at it any more")

	# The next table is an ordinary one.
	menu._quick_game()
	await _until(_on_table)
	game = get_tree().current_scene
	await _until(func() -> bool: return game.can_act() and not game.view.hud.announcing())
	_check(game.lesson == null and game.view.coach == null and game.lesson_page().is_empty() and game.can_swap(), "a quick game is no tutorial")

	# How often careless and careful beginners win what follows the lesson.
	for skill in [0, 1]:
		var won := 0
		for i in range(200):
			won += int(_simulate(skill, i + 1))
		print("[frontline_lesson] a player like the %s bot wins %d %%" % [["Easy", "Normal"][skill], won / 2])
		_check(won >= 150, "the tutorial is too hard")
	_finish()

func _simulate(skill: int, p_seed: int) -> bool:
	var lesson := FrontLesson.new()
	var sim := FrontSim.new()
	lesson.deal(sim, p_seed)
	var bots: Array[FrontBot] = [FrontBot.new(skill, p_seed), lesson.make_bot(p_seed)]
	while not sim.match_over:
		sim.start_round()
		lesson.open_round(sim)
		while not sim.round_over:
			var s := sim.turn_seat
			var act := bots[s].choose_action(sim, s)
			if s == 0 and sim.round_no == 1:
				# What the lesson asks for.
				act = bots[0]._pass()
				var want := FrontLesson.FIRST if sim.seats[0].hand.has(FrontLesson.FIRST) else FrontLesson.SECOND
				if sim.seats[0].hand.has(want):
					act = bots[0]._act(sim.seats[0].hand.find(want), sim.play_options(0, want, 1)[0])
			sim.submit_action(s, int(act.card_idx), int(act.row), int(act.target_seat), int(act.target_uid))
		if not sim.match_over:
			sim.make_offers()
			lesson.offer(sim)
			for s in range(2):
				sim.pick_draft(s, 0)
	return sim.seats[0].crowns > sim.seats[1].crowns
