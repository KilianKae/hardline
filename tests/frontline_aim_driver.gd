extends Node
## Plays Frontline with real mouse events; see frontline_aim.gd.

var _fails := 0
var _shots := ""
var _game: Node

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_shots = a.substr(8)
	_run()

func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails += 1
		printerr("[FAIL] ", msg)

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

func _my_turn() -> bool:
	for _i in range(400):
		if _game.can_act():
			return true
		if int(_game.phase) == FrontServer.Phase.ROUND_END:
			return false
		await _wait(0.05)
	_check(false, "my turn never came")
	return false

func _shot(shot_name: String) -> void:
	if _shots == "":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_shots, shot_name])

func _move(to: Vector2, held: bool) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = to
	ev.global_position = to
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	get_viewport().push_input(ev, true)

func _button(at: Vector2, down: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.position = at
	ev.global_position = at
	ev.pressed = down
	get_viewport().push_input(ev, true)

func _click(at: Vector2) -> void:
	_move(at, false)
	_button(at, true)
	_button(at, false)

func _hand_with(want_aim: bool) -> int:
	for i in range(_game.hand.size()):
		if (_game.options(i).size() > 1) == want_aim:
			return i
	return -1

func _spot(o: Dictionary) -> Vector2:
	var own: bool = int(o.seat) == int(_game.my_seat)
	return _game.view.unit_pos_or_row(int(o.uid), own, int(o.row))

func _run() -> void:
	await _wait(0.8)
	_game = get_tree().current_scene
	var srv: FrontServer = _game.server
	await _my_turn()
	await _wait(2.2)
	await _shot("1_open")
	var old: Array = _game.hand.duplicate()
	_click(_game.view._swap_rect.get_center())
	await _wait(0.2)
	_check(int(_game.seat_state(_game.my_seat).rerolls_left) == 1 and _game.hand.size() == old.size(), "SWAP CARD button should swap one card")
	var ways := {"click": 0, "double": 0, "drag": 0}
	var turn := 0
	while turn < 9 and await _my_turn():
		await _wait(0.15)
		turn += 1
		var i := _hand_with(true)
		if i < 0:
			i = _hand_with(false)
			if i < 0:
				break
			_click(_game.view.hand_card_center(i))
			await _wait(0.25)
			await _shot("turn_%d_land" % turn)
			continue
		var opts: Array = _game.options(i)
		var pick: Dictionary = opts[opts.size() - 1]
		var at: Vector2 = _game.view.hand_card_center(i)
		var plays: int = srv.stats.plays
		var step: int = srv.sim.step_no
		var want: Dictionary = _game.forecast(i, pick)
		var before: int = srv.sim.seat_power(_game.target_seat)
		var way: String = ["drag", "click", "double"][turn % 3]
		match way:
			"click":
				_click(at)
				_check(_game.aiming and srv.stats.plays == plays, "a click should aim, not play")
				_move(_spot(pick), false)
				await _wait(0.1)
				await _shot("turn_%d_aim" % turn)
				_click(_spot(pick))
			"double":
				pick = opts[0]
				want = _game.forecast(i, pick)
				_click(at)
				await _wait(0.1)
				_click(_game.view.hand_card_center(i))
			"drag":
				_move(at, false)
				_button(at, true)
				_move(at + Vector2(0, -60), true)
				_move(_spot(pick), true)
				await _wait(0.1)
				await _shot("turn_%d_drag" % turn)
				_button(_spot(pick), false)
		await _wait(0.1)
		_check(srv.stats.plays > plays, "%s should play the card" % way)
		ways[way] += 1
		if srv.sim.step_no == step + 1 and not want.is_empty() \
				and not srv.sim.round_over and int(want.rival) != 0:
			var got: int = srv.sim.seat_power(_game.target_seat) - before
			# My own end-of-turn effects may add to the hit; never take from it.
			_check(got <= int(want.rival), "%s hit for %d, forecast %d" % [way, got, int(want.rival)])
		await _shot("turn_%d_hit" % turn)
	# Long games end by passing, which has to wait for my turn.
	for _k in range(500):
		if int(_game.phase) == FrontServer.Phase.ROUND_END:
			break
		if _game.can_act():
			_click(_game.view._pass_rect.get_center())
		await _wait(0.05)
	await _wait(0.3)
	await _shot("9_round_end")
	_check(int(_game.phase) == FrontServer.Phase.ROUND_END, "round should end")
	_check(srv.stats.rejected == 0, "%d plays rejected" % srv.stats.rejected)
	_check(srv.sim.check_invariants() == "", srv.sim.check_invariants())
	# Out of time: once plays a card, twice in a row passes.
	srv._begin_round()
	var me: FrontSim.Seat = srv.sim.seats[_game.my_seat]
	srv.sim.turn_seat = _game.my_seat
	srv._bot_timers.clear()
	var had := me.hand_insts.size()
	srv._on_turn_timeout(_game.my_seat)
	_check(me.hand_insts.size() != had and not me.passed or me.hand_insts.is_empty(), "first timeout should play a card")
	if not srv.sim.round_over and not me.passed:
		srv.sim.turn_seat = _game.my_seat
		srv._on_turn_timeout(_game.my_seat)
		_check(me.passed, "second timeout in a row should pass")
	# The draft: time runs out, then a player leaves in the middle of it.
	srv.sim.round_over = false
	for how in ["timeout", "leave"]:
		srv._bot_timers.clear()
		await _wait(0.1)
		while _game.is_playing_back():
			await _wait(0.05)
		srv._begin_draft()
		await _wait(0.4)
		_check(_game.choice.is_open() and _game.choice.cards.size() >= 3, "%s: the draft should open" % how)
		var cards := me.hand_insts.size() + me.deck_insts.size() + me.discard_insts.size() + (me.rows[0] as Array).size() + (me.rows[1] as Array).size()
		if how == "timeout":
			srv.left = 0.0
		else:
			srv.peer_gone(Net.local_id)
		await _wait(0.4)
		for _i in range(30):  # the screen follows the host a moment later
			if how == "timeout" and _game.choice.visible:
				await _wait(0.1)
		_check(srv.phase == FrontServer.Phase.PLAY and me.offer.is_empty(), "%s: the next round should start" % how)
		_check(how == "leave" or not _game.choice.visible, "%s: the draft should close" % how)
		_check(me.hand_insts.size() + me.deck_insts.size() + me.discard_insts.size() + (me.rows[0] as Array).size() + (me.rows[1] as Array).size() == cards + 1, "%s: one card should be drafted" % how)
	print("[frontline_aim] %s %s" % ["ALL PASSED" if _fails == 0 else "%d FAILURES" % _fails, str(ways)])
	get_tree().quit(1 if _fails > 0 else 0)
