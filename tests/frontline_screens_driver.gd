extends Node
## See frontline_screens.gd.

const P := FrontServer.Phase
const Look := preload("res://tests/frontline_look_driver.gd")
const S := FrontCampaign.Stop
const ALL := ["camp", "foe", "road", "travel", "act", "look", "rest", "parted", "market", "event", "shrine", "deck", "drop", "spoils"]

## What FrontCamp needs of the game.
class Table extends Control:
	var war := {}
	var coop := true
	var phase := 0
	var phase_left := 21.0
	var timed := true
	var ready_sent := false
	var choice := FrontChoice.new()
	var asked: Array = []
	func ask(what: int, a := 0, b := 0) -> void: asked.append([what, a, b])
	func send_ready() -> void: ready_sent = true
	func is_playing_back() -> bool: return false
	func solo_table() -> bool: return (war.who as Array).filter(func(h: Dictionary) -> bool: return not bool(h.bot)).size() <= 1
	func alone() -> bool: return (war.who as Array).size() <= 1

var _out := ""
var _shots: Array = ALL
var _heroes := [1, 4]
var _act := 0
var _seed := 7
var _fails := 0
var _perf := false
var _from := 0             # microseconds, where this frame's scripts began
var _cost: Array = []

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_shots = Array(a.substr(8).split(","))
		elif a.begins_with("--heroes="):
			_heroes = Array(a.substr(9).split(",")).map(func(s: String) -> int: return int(s))
		elif a.begins_with("--act="):
			_act = int(a.substr(6))
		elif a.begins_with("--seed="):
			_seed = int(a.substr(7))
		elif a.begins_with("--out="):
			_out = a.substr(6)
		elif a == "--perf":
			_perf = true
	process_priority = -1000
	RenderingServer.frame_pre_draw.connect(func() -> void: _cost.append((Time.get_ticks_usec() - _from) / 1000.0))
	_run()

func _process(_delta: float) -> void:
	_from = Time.get_ticks_usec()
	if _out != "":
		Look.draw_anyway()     # macOS stops drawing covered windows

func _run() -> void:
	Net.local_id = 1
	await FrontFaces.bake(self)
	for n: int in _heroes:
		for shot: String in _shots if not _perf else []:
			await _show(shot, n)
	if _out == "":
		await _keys()
		await _pads()
	if _perf:
		await _measure()
	print("[frontline_screens] %s" % ("ALL PASSED" if _fails == 0 else "%d FAILURES" % _fails))
	FrontFaces.clear()
	get_tree().quit(1 if _fails > 0 else 0)

func _show(shot: String, n: int) -> void:
	var g := Table.new()
	add_child(g)
	g.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var camp := FrontCamp.new()
	camp.game = g
	g.add_child(camp)
	camp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	g.add_child(g.choice)
	g.choice.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var secs := 1.6
	match shot:
		"camp": _war(g, P.CAMP, n, -1, false)
		"foe": _war(g, P.CAMP, n, S.ELITE if _act == 0 else S.BOSS)
		"road", "travel": _war(g, P.ROAD, n, 2)
		"act":
			_war(g, P.ROAD, n, -1)
			secs = 1.2
		"look": _war(g, P.MARKET, n, S.MERCHANT)
		"rest", "parted": _war(g, P.REST, n, S.CAMP)
		"market": _war(g, P.MARKET, n, S.MERCHANT)
		"event": _war(g, P.EVENT, n, S.EVENT)
		"shrine": _war(g, P.SHRINE, n, S.SHRINE)
		"deck", "drop": _war(g, P.ROAD, n, 2)
		"spoils": _war(g, P.SPOILS, n, S.FIGHT)
	FrontFaces.need(self, FrontCards.all_ids().filter(FrontCards.can_upgrade).map(func(id: int) -> int: return id + FrontCards.UP))  # as the game does
	if shot == "road" and n == 1:
		g.war.news = "The bet is lost. The innkeeper smiles, and keeps your gold."
	if shot == "spoils":
		FrontFaces.need(self, [31, 12, 22])
		g.choice.skip_text = "Leave it for 15 gold"
		g.choice.open([31, 12, 22], "Choose your reward", "It joins your deck for the rest of the war.", ["", "", ""])
	if shot == "parted":
		g.war.cleared = true
		g.war.drops = 1
		g.war.camp = FrontWar.Camp.PART
	if shot == "drop":
		g.war.drops = 1
	camp._act_told = _act if shot != "act" else -1
	await _wait(0.5)
	match shot:
		"travel":
			var to := int(g.war.roads[0])
			g.war.here = to
			g.war.trail = (g.war.trail as Array) + [to]
			g.war.roads = []
			secs = 0.7
		"look": camp.press("map")
		"deck": camp.press("deck")
		"parted": camp.deck.close()
		"drop":
			await _wait(0.4)
			camp.press("card3")
		"market": camp.stops._focus = "buy0" if n == 1 else "buy2"
		"event": camp.stops._focus = "vote1"
	await _wait(secs)
	_check_spots(camp, "%s, %d heroes" % [shot, n])
	if _out != "":
		var img := get_viewport().get_texture().get_image()
		if get_viewport().use_hdr_2d:
			img.linear_to_srgb()
		img.save_jpg("%s_%s_%d.jpg" % [_out, shot, n], 0.88)
	g.queue_free()
	await get_tree().process_frame

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fail(what)

## A key as the game would pass it on: the choice first, then the camp.
func _tap(g: Table, camp: FrontCamp, code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	for page: FrontScreen in [camp, camp.map, camp.stops, camp.deck]:
		page._t = maxf(page._t, FrontScreen.CALM)      # nobody presses on the very frame it opens
	var open := g.choice.is_open()
	get_viewport().push_input(e, true)
	if not open:
		camp.key(e)
	for _i in range(3):
		await get_tree().process_frame

## The rewards by keys: a look at deck and map and back, and leaving the cards.
func _keys() -> void:
	var g := Table.new()
	add_child(g)
	g.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var camp := FrontCamp.new()
	camp.game = g
	g.add_child(camp)
	camp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	g.add_child(g.choice)
	g.choice.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_war(g, P.SPOILS, 1, S.FIGHT)
	g.choice.skip_text = "Leave it for 15 gold"
	g.choice.open([31, 12, 22], "Choose your reward", "", ["", "", ""])
	var left := [0]
	g.choice.skipped.connect(func() -> void: left[0] += 1)
	await _wait(0.2)
	await _tap(g, camp, KEY_D)
	_check(camp.deck.visible and not g.choice.visible, "D shows the deck over the rewards")
	await _tap(g, camp, KEY_D)
	_check(not camp.deck.visible and g.choice.is_open(), "D again brings the rewards back")
	await _tap(g, camp, KEY_TAB)
	_check(camp.map.visible and not g.choice.visible, "Tab shows the map over the rewards")
	await _tap(g, camp, KEY_TAB)
	_check(not camp.map.visible and g.choice.is_open(), "Tab again brings the rewards back")
	await _tap(g, camp, KEY_DOWN)
	_check(g.choice._on_skip, "down reaches the button that leaves the cards")
	g.choice.confirm()
	_check(left[0] == 1, "confirming there leaves them")
	# The time runs out while I look at my deck.
	await _tap(g, camp, KEY_D)
	_war(g, P.ROAD, 1, 2)
	await _wait(0.2)
	_check(camp.map.visible and not g.choice.is_open() and not g.choice.aside, "the rewards close while I look away")
	# Keys on the map: to a way and there; a card that goes home.
	await _tap(g, camp, KEY_1)
	_check(g.asked == [[FrontWarServer.Ask.VOTE, 0, P.ROAD]], "1 votes for the first way: %s" % str(g.asked))
	g.asked.clear()
	g.war.drops = 1
	await _wait(0.2)
	_check(camp.deck.visible and camp.deck.picking, "a card that may go home opens the deck")
	await _tap(g, camp, KEY_SPACE)
	_check(camp._spots.has("yes") and g.asked.is_empty(), "it asks before a card leaves")
	await _tap(g, camp, KEY_SPACE)
	_check(g.asked.size() == 1 and g.asked[0][0] == FrontWarServer.Ask.DROP, "yes sends it home")
	g.queue_free()
	await get_tree().process_frame

## The same with a pad: every event goes the way frontline.gd sends it.
func _pads() -> void:
	var g := Table.new()
	add_child(g)
	g.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var camp := FrontCamp.new()
	camp.game = g
	g.add_child(camp)
	camp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	g.add_child(g.choice)
	g.choice.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _page(g, camp, P.CAMP, 1, -1, false)
	_check(camp._focus == "go", "the warcamp starts on the way out")
	await _button(g, camp, JOY_BUTTON_DPAD_UP)
	_check(camp._focus != "go" and camp._spots.has(camp._focus), "the pad moves up from it: %s" % camp._focus)
	await _stick(g, camp, JOY_AXIS_LEFT_Y, 1.0)
	_check(camp._focus == "go", "the stick moves back down: %s" % camp._focus)
	await _button(g, camp, JOY_BUTTON_A)
	_check(g.ready_sent, "A begins the war")
	await _page(g, camp, P.ROAD, 1, 2)
	await _button(g, camp, JOY_BUTTON_Y)
	_check(camp.deck.visible, "Y opens the deck")
	await _button(g, camp, JOY_BUTTON_B)
	_check(camp.map.visible and not camp.deck.visible, "B closes it")
	g.asked.clear()
	await _button(g, camp, JOY_BUTTON_DPAD_RIGHT)
	await _button(g, camp, JOY_BUTTON_A)
	_check(g.asked.size() == 1 and g.asked[0][0] == FrontWarServer.Ask.VOTE, "A on the map chooses a way: %s at %s" % [g.asked, camp.map._focus])
	await _page(g, camp, P.MARKET, 1, S.MERCHANT)
	g.asked.clear()
	await _button(g, camp, JOY_BUTTON_A)
	_check(g.asked == [[FrontWarServer.Ask.BUY, 0, 0]], "A buys the first ware: %s" % str(g.asked))
	await _stick(g, camp, JOY_AXIS_LEFT_X, 1.0)
	_check(camp.stops._focus == "buy1", "the stick goes to the next: %s" % camp.stops._focus)
	await _button(g, camp, JOY_BUTTON_BACK)
	_check(camp.map.visible, "Back shows the map")
	await _button(g, camp, JOY_BUTTON_BACK)
	_check(camp.stops.visible, "Back again closes it")
	await _button(g, camp, JOY_BUTTON_DPAD_DOWN)
	_check(camp.stops._focus == "leave", "down goes to the way out: %s" % camp.stops._focus)
	g.asked.clear()
	await _button(g, camp, JOY_BUTTON_A)
	_check(g.asked.size() == 1 and g.asked[0][0] == FrontWarServer.Ask.LEAVE, "A there marches on")
	for page: Array in [[P.REST, S.CAMP, "rest", FrontWarServer.Ask.REST], [P.SHRINE, S.SHRINE, "vote", FrontWarServer.Ask.VOTE]]:
		await _page(g, camp, page[0], 1, page[1])
		await _button(g, camp, JOY_BUTTON_DPAD_RIGHT)
		g.asked.clear()
		await _button(g, camp, JOY_BUTTON_A)
		_check(g.asked == [[page[3], 1, P.SHRINE if page[0] == P.SHRINE else 0]], "right and A take the second of %s: %s at %s" % [page[2], g.asked, camp.stops._focus])
	await _page(g, camp, P.EVENT, 1, S.EVENT)
	await _button(g, camp, JOY_BUTTON_DPAD_DOWN)
	_check(camp.stops._focus == "vote1", "down goes through what an event offers: %s" % camp.stops._focus)
	# The rewards: look at the deck, come back, leave the cards.
	_war(g, P.SPOILS, 1, S.FIGHT)
	g.choice.skip_text = "Leave it for 15 gold"
	g.choice.open([31, 12, 22], "Choose your reward", "", ["", "", ""])
	var left := [0]
	g.choice.skipped.connect(func() -> void: left[0] += 1)
	await _wait(0.2)
	await _button(g, camp, JOY_BUTTON_Y)
	_check(camp.deck.visible and not g.choice.visible, "Y shows the deck over the rewards")
	await _button(g, camp, JOY_BUTTON_B)
	_check(not camp.deck.visible and g.choice.is_open(), "B brings the rewards back")
	await _wait(0.6)
	await _button(g, camp, JOY_BUTTON_DPAD_DOWN)
	_check(g.choice._on_skip, "down reaches the button that leaves the cards")
	await _button(g, camp, JOY_BUTTON_A)
	_check(left[0] == 1, "A there leaves them")
	g.queue_free()
	await get_tree().process_frame

## Puts another page on, without the banner walking there first.
func _page(g: Table, camp: FrontCamp, phase: int, n: int, kind: int, begun := true) -> void:
	camp._was = Vector2i(-1, -2)
	_war(g, phase, n, kind, begun)
	await _wait(0.2)

func _button(g: Table, camp: FrontCamp, b: JoyButton) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.pressed = down
		e.pressure = 1.0 if down else 0.0
		await _send(g, camp, e)

func _stick(g: Table, camp: FrontCamp, axis: JoyAxis, to: float) -> void:
	for v: float in [to * 0.3, to * 0.6, to * 0.8, to, to * 0.4, 0.0]:
		var e := InputEventJoypadMotion.new()
		e.axis = axis
		e.axis_value = v
		await _send(g, camp, e)

func _send(g: Table, camp: FrontCamp, e: InputEvent) -> void:
	for page: FrontScreen in [camp, camp.map, camp.stops, camp.deck]:
		page._t = maxf(page._t, FrontScreen.CALM)      # nobody presses on the very frame it opens
	var open := g.choice.is_open()
	get_viewport().push_input(e, true)
	if not open and not e.is_action_pressed("ui_cancel"):      # the game would pause at that
		camp.key(e)
	elif g.choice.is_open() and e.is_action_pressed("ui_accept"):
		g.choice.confirm()
	for _i in range(3):
		await get_tree().process_frame

## Script time of a frame (every _process and _draw, up to the renderer), in milliseconds.
func _measure() -> void:
	for n: int in _heroes:
		var g := Table.new()
		add_child(g)
		g.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var camp := FrontCamp.new()
		camp.game = g
		g.add_child(camp)
		camp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		g.add_child(g.choice)
		for page: Array in [["warcamp", P.CAMP, -1], ["act card", P.ROAD, -1], ["map", P.ROAD, 2], ["merchant", P.MARKET, S.MERCHANT], ["campfire", P.REST, S.CAMP], ["event", P.EVENT, S.EVENT], ["shrine", P.SHRINE, S.SHRINE]]:
			camp._was = Vector2i(-1, -2)
			_war(g, page[1], n, page[2], page[0] != "warcamp")
			_cost.clear()
			await _wait(2.5 if page[0] == "warcamp" else 3.0)
			var first: float = _cost.slice(0, 4).max()
			var rest := _cost.slice(4)
			rest.sort()
			print("[frontline_screens] %d heroes, %s: median %.2f ms, 99%% %.2f ms, worst %.2f ms, on opening %.2f ms (%d frames)" % [n, page[0],
				rest[rest.size() / 2], rest[int(rest.size() * 0.99)], rest[-1], first, rest.size()])
		g.queue_free()
		await get_tree().process_frame

func _wait(sec: float) -> void:
	var end := Time.get_ticks_msec() + int(sec * 1000)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame

## Whatever can be pressed is on the screen, and nothing lies over it.
func _check_spots(camp: FrontCamp, what: String) -> void:
	var all := Rect2(Vector2.ZERO, camp.size).grow(0.5)
	var ids := camp._spots.keys()
	if ids.is_empty() and not ("spoils" in what or "act" in what or "travel" in what):
		_fail("%s: nothing to press" % what)
	for i in range(ids.size()):
		var r: Rect2 = camp._spots[ids[i]]
		if not all.encloses(r):
			_fail("%s: %s leaves the screen (%s in %s)" % [what, ids[i], r, camp.size])
		for j in range(i):
			if r.grow(-1.0).intersects((camp._spots[ids[j]] as Rect2).grow(-1.0)):
				_fail("%s: %s covers %s" % [what, ids[i], ids[j]])

func _fail(what: String) -> void:
	_fails += 1
	printerr("[frontline_screens] FAIL: %s" % what)

## A made-up FR_WAR in `phase`, the warband standing on the first stop of `kind` (or after two stops: 2 in ROAD).
func _war(g: Table, phase: int, n: int, kind: int, begun := true) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed
	var w := FrontWar.create(1, _seed)
	var ids: Array = []
	for i in range(n):
		ids.append(w.enlist(["Kestrel", "Isolde", "Bram", "Wren"][i], i, i == 3, ids, rng))
	w.act = _act
	var stops := FrontCampaign.act_map(_seed, _act)
	var trail: Array = []
	if phase == P.ROAD and kind == 2:
		trail = [0, int(stops[0].next[0])]
	elif kind >= 0:
		for s: Dictionary in stops:
			if int(s.kind) == kind:
				trail = _to(stops, int(s.id))
				break
	var here: int = -1 if trail.is_empty() else trail[-1]
	var deck: Array = Array((w.heroes[0].run as FrontRun).deck)
	var up: Array = deck.filter(func(id: int) -> bool: return id < FrontCards.UP and id >= 0)
	deck = deck.map(func(id: int) -> int: return id + FrontCards.UP if id == int(up[0]) else id)
	var who: Array = []
	for i in range(n):
		who.append({"id": i + 1, "name": ["Kestrel", "Isolde", "Bram", "Wren"][i], "bot": i == 3, "color": i, "faction": i, "ready": i == 1, "cards": 16, "won": [4], "busy": i == 2,
			"deeds": {"damage": 63 + i * 9, "kills": 8} if begun else {}, "gold": 30 + i * 20, "drops": 0, "chose": i == 1})
	var roads: Array = []
	if phase == P.ROAD:
		roads = range(stops.size()).filter(func(i: int) -> bool: return int(stops[i].layer) == 0) if here < 0 else (stops[here].next as Array).duplicate()
	var tale := int(stops[here].event) if here >= 0 and int(stops[here].kind) == S.EVENT else -1
	if phase == P.EVENT and tale < 0:
		tale = _seed % FrontCampaign.EVENTS.size()
	var foe := {}
	if here >= 0 and FrontCampaign.is_battle(int(stops[here].kind)) and phase == P.CAMP:
		foe = FrontCampaign.foe_info(int(stops[here].kind), int(stops[here].foe)).duplicate()
		foe.merge(FrontWar.size_up(int(stops[here].kind), int(stops[here].foe), _act, n, 1, false), true)
		foe.merge({"kind": int(stops[here].kind), "act": _act})
	w.lives = 1 if begun else 2
	w.relics.assign([0, 3, 5] if begun else [])
	var can: Array = []
	for i in range(n):
		who[i].gold = 52 if i == 0 else who[i].gold
		w.heroes[i].gold = who[i].gold
	for o: Dictionary in FrontCampaign.EVENTS[maxi(0, tale)].options:
		can.append(w._can_bear(o.do, range(n)))        # by the rules, so that a picture never shows what cannot be
	if phase == P.REST and n > 1:
		who[0].merge({"camp": 1, "chose": true}, true)
		who[1].camp = 0
	if phase == P.SPOILS:
		who[0].busy = true
	var votes := {}
	if n > 1 and phase in [P.ROAD, P.EVENT, P.SHRINE]:
		var likely := can.find(true) if phase == P.EVENT else 0
		if likely >= 0:
			votes = {2: likely, 4: likely}
	g.phase = phase
	g.timed = n > 1
	g.war = {"phase": phase, "host": 1, "grade": 1, "at": 1, "lives": 1 if begun else 2, "max_lives": 2, "relics": [0, 3, 5] if begun else [], "warpath": false, "supplies": begun,
		"begun": begun, "over": false, "won": false, "seed": _seed, "act": _act, "here": here, "trail": trail, "cleared": false, "roads": roads, "shrine": [1, 4, 7] if phase == P.SHRINE else [],
		"tale": tale, "can": can, "battles": 2, "oath": 2, "oaths": 1, "morale": false,
		"votes": votes, "who": who, "allies": 1 if n == 4 else 0, "foe": foe, "news": "", "reward": [], "badges": [], "deck": deck if begun else [], "gold": 52, "drops": 0,
		"stall": {"items": [{"kind": "card", "id": 21, "price": 50, "sold": false}, {"kind": "card", "id": 8, "price": 40, "sold": true}, {"kind": "card", "id": int(up.filter(func(id: int) -> bool: return id != int(up[0]))[0]) + FrontCards.UP, "price": 45, "sold": false},
			{"kind": "drop", "id": -1, "price": 30, "sold": false}, {"kind": "relic", "id": 9, "price": 85, "sold": false}, {"kind": "life", "id": -1, "price": 60, "sold": false}]} if phase == P.MARKET else {},
		"camp": 1 if phase == P.REST and n > 1 else -1, "skip_gold": 15}

## A way from the first layer to this stop.
static func _to(stops: Array, id: int) -> Array:
	var out: Array = [id]
	while int(stops[out[0]].layer) > 0:
		for s: Dictionary in stops:
			if (s.next as Array).has(out[0]):
				out.push_front(int(s.id))
				break
	return out
