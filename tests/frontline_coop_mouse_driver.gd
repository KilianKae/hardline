extends Node
## See frontline_coop_mouse.gd.

const P := FrontServer.Phase

var _fails := 0
var _g: Node
var _pings := 0

func _ready() -> void:
	_run.call_deferred()
	get_tree().create_timer(110.0).timeout.connect(func() -> void:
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

func _tap(key: Key) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = key
		e.pressed = down
		get_viewport().push_input(e, true)
	await get_tree().process_frame

## Presses a button until it has done its work: a title card may still take the first click.
func _press(id: String, done: Callable, what: String, sec := 8.0) -> bool:
	var end := Time.get_ticks_msec() + int(sec * 1000)
	while not bool(done.call()):
		if Time.get_ticks_msec() > end:
			_check(false, "never happened: %s (button %s of %s)" % [what, id, str(_g._camp._spots.keys())])
			return false
		if _g._camp.visible and _g._camp._spots.has(id):
			await _click((_g._camp._spots[id] as Rect2).get_center())
		await get_tree().create_timer(0.1).timeout
	return true

## Sets the warband before a stop of this kind and goes there over the map.
func _travel(kind: int) -> bool:
	var srv: FrontWarServer = _g.server
	var war := srv.war
	for act in range(3):
		var map := FrontCampaign.act_map(war.seed, act)
		for s: Dictionary in map:
			for id: int in s.next:
				if int(map[id].kind) != kind:
					continue
				var way := [int(s.id)]
				while int(map[way[0]].layer) > 0:
					way.push_front(int(map.filter(func(m: Dictionary) -> bool: return (m.next as Array).has(way[0]))[0].id))
				war.act = act
				war.trail.assign(way)
				war.here = way[-1]
				war.finish_stop()
				srv._onward()
				await _until(func() -> bool: return _g.phase == P.ROAD and _g._camp.map.visible, "the map opens")
				return await _press("vote%d" % war.roads.find(id), func() -> bool: return war.here == id, "a click on the map goes to the %s" % FrontCampaign.STOPS[kind].name)
	_check(false, "no %s anywhere" % FrontCampaign.STOPS[kind].name)
	return false

## The stops that are no battle, each by its own buttons.
func _stops() -> void:
	var srv: FrontWarServer = _g.server
	var war := srv.war
	var me: Dictionary = war.heroes[srv.hero_of[Net.local_id]]
	var run: FrontRun = me.run

	# The merchant: buy the removal, send a card home, leave.
	if await _travel(FrontCampaign.Stop.MERCHANT):
		await _until(func() -> bool: return _g.phase == P.MARKET, "the merchant")
		me.gold = 200
		srv._send_war()
		var items: Array = me.stall.items
		var drop: int = range(items.size()).filter(func(i: int) -> bool: return str(items[i].kind) == "drop")[0]
		await _press("buy%d" % drop, func() -> bool: return int(me.drops) == 1, "a click buys")
		_check(int(me.gold) == 200 - int(items[drop].price), "the merchant took %d" % (200 - int(me.gold)))
		var cards := run.deck.size()
		await _press("part", func() -> bool: return _g._camp.deck.visible, "the deck opens to part with a card")
		await _press("card1", func() -> bool: return _g._camp._spots.has("yes"), "a click picks the card")
		await _press("yes", func() -> bool: return run.deck.size() == cards - 1, "the card goes home")
		await _press("leave", func() -> bool: return war.cleared, "the merchant is left behind")

	# A look at the deck and back, by keys.
	if await _travel(FrontCampaign.Stop.CAMP):
		await _until(func() -> bool: return _g.phase == P.REST and _g._camp.stops.visible, "the campfire")
		await _tap(KEY_D)
		await _until(func() -> bool: return _g._camp.deck.visible, "D opens the deck", 2.0)
		await _tap(KEY_D)
		await _until(func() -> bool: return _g._camp.stops.visible, "D closes it", 2.0)
		await _tap(KEY_TAB)
		await _until(func() -> bool: return _g._camp.map.visible, "Tab opens the map", 2.0)
		await _tap(KEY_TAB)
		await _until(func() -> bool: return _g._camp.stops.visible, "Tab closes it", 2.0)
		await _press("rest1", func() -> bool: return war.cleared, "a click chooses the drill")
		await _until(func() -> bool: return _g.phase == P.SPOILS and _g.choice.is_open(), "the drill offers an upgrade")
		var gold := int(me.gold)
		await _tap(KEY_TAB)
		await _until(func() -> bool: return _g._camp.map.visible and not _g.choice.is_open(), "Tab shows the map before I choose", 2.0)
		await _tap(KEY_TAB)
		await _until(func() -> bool: return _g.choice.is_open(), "and the cards again", 2.0)
		await _click(_g.choice.skip_rect().get_center())
		await _until(func() -> bool: return int(me.gold) == gold + FrontWar.SKIP_GOLD, "a click leaves the reward for gold", 3.0)

	if await _travel(FrontCampaign.Stop.EVENT):
		await _until(func() -> bool: return _g.phase == P.EVENT, "the event")
		var can := range(war.options().size()).filter(func(i: int) -> bool: return war.can_choose(i, srv._fielded()))
		await _press("vote%d" % can[0], func() -> bool: return war.tale < 0, "a click answers the event")
		war.shrine.clear()
		run.reward.clear()

	if await _travel(FrontCampaign.Stop.SHRINE):
		await _until(func() -> bool: return _g.phase == P.SHRINE, "the shrine")
		var relics := war.relics.size()
		await _press("vote1", func() -> bool: return war.relics.size() == relics + 1, "a click takes a relic")
		await _until(func() -> bool: return _g.phase == P.ROAD, "the map again")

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
	await _press("go", func() -> bool: return srv.phase == P.ROAD, "the war begins")
	await _press("vote1", func() -> bool: return srv.war.trail.size() == 1, "a click chooses the first road")
	if not await _until(func() -> bool: return _g.phase == P.PLAY and not _g._camp.visible and _g.can_act() and _g.hand.size() >= 8 and _g.view._hand_rects.size() == _g.hand.size(), "the battle starts"):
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
		if await _until(func() -> bool: return _g.phase == ph and not _g.is_playing_back() and _g.view._confirm_rect.size.x > 0.0, "phase %d" % ph, 14.0):
			await _click(_g.view._confirm_rect.get_center())
	if not await _until(func() -> bool: return _g.phase == P.SPOILS and _g.choice.is_open(), "my reward"):
		return _end()
	var run: FrontRun = srv.war.heroes[srv.hero_of[Net.local_id]].run
	await get_tree().process_frame
	await _click(_g.choice.card_rect(1).get_center())
	await _until(func() -> bool: return run.won.size() == 1, "a click takes the reward", 3.0)
	_check(srv.war.at == 1, "one battle won, not %d" % srv.war.at)
	await _press("vote0", func() -> bool: return srv.war.trail.size() == 2, "a vote chooses the road")
	run.reward.clear()
	await _stops()
	_end()
