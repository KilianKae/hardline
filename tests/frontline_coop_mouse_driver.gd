extends Node
## See frontline_coop_mouse.gd.

const P := FrontServer.Phase

var _fails := 0
var _g: Node
var _pings := 0

func _ready() -> void:
	_run.call_deferred()
	get_tree().create_timer(45.0).timeout.connect(func() -> void:
		_check(false, "timed out")
		_end())

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		printerr("[frontline_coop_mouse] FAIL: %s" % what)

func _end() -> void:
	print("[frontline_coop_mouse] %s" % ("ALL PASSED" if _fails == 0 else "%d FAILURES" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)

func _until(what: Callable, name_s: String, sec := 8.0) -> bool:
	var end := Time.get_ticks_msec() + int(sec * 1000)
	while not bool(what.call()):
		if Time.get_ticks_msec() > end:
			_check(false, "never happened: " + name_s)
			return false
		await get_tree().process_frame
	return true

func _button(at: Vector2, down: bool, which := MOUSE_BUTTON_LEFT) -> void:
	var e := InputEventMouseButton.new()
	e.position = at
	e.button_index = which
	e.pressed = down
	get_viewport().push_input(e, true)

func _move(at: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	get_viewport().push_input(e, true)

func _click(at: Vector2, which := MOUSE_BUTTON_LEFT) -> void:
	_move(at)
	_button(at, true, which)
	await get_tree().process_frame
	_button(at, false, which)
	await get_tree().process_frame

func _spot(id: String) -> void:
	if await _until(func() -> bool: return _g._camp.visible and _g._camp._spots.has(id), "camp button " + id):
		await _click((_g._camp._spots[id] as Rect2).get_center())

func _run() -> void:
	await get_tree().create_timer(0.3).timeout
	_g = get_tree().current_scene
	var srv: FrontWarServer = _g.server
	await _spot("deck2")
	await _until(func() -> bool: return srv.faction_of(srv.players[Net.local_id]) == 2, "my deck is chosen in the camp", 3.0)
	await _spot("grade0")
	await _until(func() -> bool: return srv.war.grade == 0 and srv.war.lives == 3, "difficulty is chosen in the camp", 3.0)
	await _spot("bot+")
	await _until(func() -> bool: return srv.warband_size() == 3, "a bot joins", 3.0)
	await get_tree().process_frame
	await _spot("bot-")
	await _until(func() -> bool: return srv.warband_size() == 2, "and leaves", 3.0)
	await _spot("go")
	if not await _until(func() -> bool: return _g.phase == P.PLAY and _g.can_act() and _g.hand.size() >= 8 and _g.view._hand_rects.size() == _g.hand.size(), "the battle starts"):
		return _end()
	var b := srv.band()

	# Friends hold their cards open.
	await _until(func() -> bool: return _g.hands.size() == 2 and (_g.hands[1] as Array) == Array(b.seats[1].hand), "a friend's hand is known")
	_move(_g.view.band.plate(1).get_center())
	await _until(func() -> bool: return _g.view.band._peek == 1, "pointing at a friend shows their cards")
	_g._on_message(1, [Proto.FR_PLAN, 1, int(_g.hands[1][0]), _g.target_seat, -1, 0])
	await _until(func() -> bool: return b.acted[1] or not _g.view.band.plan(1).is_empty(), "a friend's plan is shown")

	# Drag a card onto the friend's plate.
	var from: Vector2 = _g.view.hand_card_center(0)
	var mine: int = b.seats[0].hand_insts.size()
	await _until(func() -> bool: return _g.can_give(1), "a card can be given", 3.0)
	_move(from)
	_button(from, true)
	_move(from + Vector2(20, -40))
	_move(_g.view.band.plate(1).get_center())
	_button(_g.view.band.plate(1).get_center(), false)
	await _until(func() -> bool: return b.seats[0].hand_insts.size() == mine - 1 and b.gifts[0] == 0, "dragging to a friend hands the card over", 3.0)
	await _until(func() -> bool: return _g.hand.size() == mine - 1 and _g.can_act(), "my turn goes on after a gift")

	# Play one card, then point at a unit.
	var step := b.seats[0].step
	_click(_g.view.hand_card_center(0))
	await get_tree().process_frame
	await get_tree().process_frame
	if _g.aiming:
		_g.fire_aim(0)
	await _until(func() -> bool: return b.seats[0].step > step, "a click plays a card", 3.0)
	await _until(func() -> bool: return not _g.view._unit_rects.is_empty() and not _g.aiming, "units stand on the table")
	Net.message.connect(func(_from: int, msg: Array) -> void: _pings += int(int(msg[0]) == Proto.FR_PING))
	await _click((_g.view._unit_rects[0].rect as Rect2).get_center(), MOUSE_BUTTON_RIGHT)
	await _until(func() -> bool: return _pings > 0, "a right-click points at a unit")

	# The Warcry, by its button.
	await _until(func() -> bool: return not b.enemy_turn and _g.can_act(), "my next turn")
	b.charge = b.cry_cost()
	srv._send_state()
	await _until(func() -> bool: return _g.can_cry(), "the Warcry is ready")
	await _click(_g.view.band.cry_rect.get_center())
	await _until(func() -> bool: return b.charge == 0, "a click unleashes the Warcry", 3.0)

	# Win at once, then take a reward and vote.
	await _until(func() -> bool: return not _g.is_playing_back() and not b.enemy_turn, "calm")
	b.seats[0].crowns = 1
	b.seats[1].crowns = 1
	for u in range(9):
		b._spawn_unit(b.seats[0], 0, FrontSim.CardInst.new(9000 + u, FrontCards.C_TROOPER_TOKEN, 0, true), 60, false, false, [])
	b._pass(b.seats[2], [])
	b._pass(b.seats[1], [])
	if await _until(func() -> bool: return _g.can_act(), "my last turn"):
		await _click(_g.view._pass_rect.get_center())
	for ph: int in [P.ROUND_END, P.RESULTS]:
		if await _until(func() -> bool: return _g.phase == ph and not _g.is_playing_back() and _g.view._confirm_rect.size.x > 0.0, "phase %d" % ph, 12.0):
			await _click(_g.view._confirm_rect.get_center())
	if not await _until(func() -> bool: return _g.phase == P.SPOILS and _g.choice.is_open(), "my reward"):
		return _end()
	var run: FrontRun = srv.war.heroes[srv.hero_of[Net.local_id]].run
	await get_tree().process_frame
	await _click(_g.choice.card_rect(1).get_center())
	await _until(func() -> bool: return run.won.size() == 1, "a click takes the reward", 3.0)
	await _spot("vote1")
	await _until(func() -> bool: return srv.war.path.size() == 1, "a vote chooses the road", 3.0)
	await _until(func() -> bool: return srv.war.at == 1, "one Warlord beaten", 3.0)
	_end()
